import type { AuthVariables } from '@kamaalio/kamaal-auth-hono';
import type { RequestLogger } from '@tcg/http/logging';
import type { CardImportProgress } from '@tcg/http/progress';
import type { Context } from 'hono';
import type { Input, Next } from 'hono';
import type { RequestIdVariables } from 'hono/request-id';

import type { Auth } from './auth/client.ts';
import { getSession, type ApplicationAuthModule } from './auth/module.ts';
import type { UserPreferencesRepository } from './auth/repository.ts';
import { imagesLogger } from './card-images/logging.ts';
import type { CardImageMaterializer } from './card-images/materializer.ts';
import type { CardImageOriginClient } from './card-images/origin-client.ts';
import type { CardImageRepository } from './card-images/repository.ts';
import type { CardImageScheduler } from './card-images/scheduler.ts';
import { CardImageService } from './card-images/service.ts';
import type { CardCatalog } from './card-pricing/catalog.ts';
import type { PricingClient } from './card-pricing/client.ts';
import { pricingLogger } from './card-pricing/logging.ts';
import type { CardPricingRepository } from './card-pricing/repository.ts';
import { CardPricingService } from './card-pricing/service.ts';
import { CardMutations } from './cards/application/mutations.ts';
import type { OfflineRead } from './cards/application/offline-collection.ts';
import { cardsLogger } from './cards/logging.ts';
import type { CardRepository } from './cards/repository.ts';
import type { CardPresentation } from './cards/utils/cards.ts';
import type { CollectionRepository } from './collections/repository.ts';
import type { ApplicationConfig } from './config.ts';
import type { ForexClient } from './forex/client.ts';
import type { Currency } from './forex/currencies.ts';
import { DISPLAY_TIME_ZONE_HEADER } from './forex/display-locale.ts';
import type { ForexRepository } from './forex/repository.ts';
import { ForexService } from './forex/service.ts';
import type { Persistence } from './persistence/contracts.ts';
import type { RequestLimits } from './request-security.ts';
import { SetsService } from './sets/service.ts';
import type { ObjectStorageClient } from './storage/client.ts';

export interface InjectedContext {
  config: ApplicationConfig;
  forexClient: ForexClient;
  persistence: Persistence;
  auth: Auth;
  pricingClient: PricingClient;
  cardCatalog?: CardCatalog;
  storageClient: ObjectStorageClient;
  imageOriginClient: CardImageOriginClient;
  cardImageWarmer: CardImageScheduler;
  cardImageMaterializer: CardImageMaterializer;
}

interface RepositoryVariables {
  offlineCollectionRepository: ReturnType<Persistence['forRequest']>['offlineCollectionRepository'];
  userPreferencesRepository: UserPreferencesRepository;
  forexRepository: ForexRepository;
  cardPricingRepository: CardPricingRepository;
  cardRepository: CardRepository;
  collectionRepository: CollectionRepository;
  wishlistRepository: ReturnType<Persistence['forRequest']>['wishlistRepository'];
  cardImageRepository: CardImageRepository;
}

interface ServiceVariables {
  cardPresentation: CardPresentation;
  offlineRead: OfflineRead;
  cardMutations: CardMutations;
  forexService: ForexService;
  cardPricingService: CardPricingService;
  cardImageService: CardImageService;
  setsService: SetsService;
}

interface LoggingVariables {
  logger: RequestLogger;
  cardImportProgress?: CardImportProgress;
}

export type HonoVariables = { authModule: ApplicationAuthModule } & {
  preferredCurrency: Currency;
  requestLimits: RequestLimits;
} & RequestIdVariables &
  InjectedContext &
  RepositoryVariables &
  ServiceVariables &
  LoggingVariables &
  AuthVariables;

export interface HonoEnvironment {
  Variables: HonoVariables;
}

export type HonoContext<P extends string = string, I extends Input = Input> = Context<HonoEnvironment, P, I>;

export function injectRequestContext({
  config,
  forexClient,
  persistence,
  auth,
  pricingClient,
  cardCatalog,
  storageClient,
  imageOriginClient,
  cardImageWarmer,
  cardImageMaterializer,
}: InjectedContext) {
  return async (c: HonoContext, next: Next) => {
    c.set('config', config);
    c.set('persistence', persistence);
    c.set('forexClient', forexClient);
    c.set('auth', auth);
    c.set('pricingClient', pricingClient);
    c.set('cardCatalog', cardCatalog);
    c.set('storageClient', storageClient);
    c.set('imageOriginClient', imageOriginClient);
    c.set('cardImageWarmer', cardImageWarmer);
    c.set('cardImageMaterializer', cardImageMaterializer);

    const repositories = persistence.forRequest(
      { requireUserId: () => getSession(c).user.id },
      {
        get cardsLogger() {
          return cardsLogger(c);
        },
        setImportProgress: progress => c.set('cardImportProgress', progress),
      },
    );

    c.set('cardPricingRepository', repositories.cardPricingRepository);
    c.set('userPreferencesRepository', repositories.userPreferencesRepository);
    c.set('offlineCollectionRepository', repositories.offlineCollectionRepository);
    c.set('cardRepository', repositories.cardRepository);
    c.set('collectionRepository', repositories.collectionRepository);
    c.set('wishlistRepository', repositories.wishlistRepository);
    c.set('forexRepository', persistence.forexRepository);
    c.set('cardImageRepository', persistence.cardImageRepository);
    const exception = { get: () => c.get('requestId') };

    const forexService = new ForexService({
      exception,
      forexClient,
      forexRepository: persistence.forexRepository,
      displayPreferences: () => {
        c.header('Vary', 'Accept-Language', { append: true });
        c.header('Vary', DISPLAY_TIME_ZONE_HEADER, { append: true });

        return {
          currency: c.get('preferredCurrency'),
          language: c.req.header('Accept-Language'),
          timeZone: c.req.header(DISPLAY_TIME_ZONE_HEADER),
        };
      },
    });

    const cardPricingService = new CardPricingService({
      exception,
      cardCatalog,
      pricingClient,
      cardImageWarmer,
      config,
      cardPricingRepository: repositories.cardPricingRepository,
      pricingCoordinator: persistence.pricingCoordinator,
      cardImageRepository: persistence.cardImageRepository,
      get pricingLogger() {
        return pricingLogger(c);
      },
      get imagesLogger() {
        return imagesLogger(c);
      },
    });

    const presentation = { cardCatalog, forexService, baseURL: config.PUBLIC_BASE_URL };
    c.set('cardPresentation', { ...presentation, cardRepository: repositories.cardRepository });
    c.set('offlineRead', { ...presentation, offlineCollectionRepository: repositories.offlineCollectionRepository });
    c.set('cardMutations', new CardMutations(repositories.cardRepository, cardPricingService, forexService));
    c.set('forexService', forexService);
    c.set('cardPricingService', cardPricingService);
    c.set(
      'cardImageService',
      new CardImageService({
        exception,
        cardImageMaterializer,
        storageClient,
        cardImageRepository: persistence.cardImageRepository,
        get imagesLogger() {
          return imagesLogger(c);
        },
        ifNoneMatch: c.req.header('If-None-Match'),
        foregroundWaitMs: config.CARD_IMAGE_FOREGROUND_WAIT_MS,
      }),
    );
    c.set(
      'setsService',
      new SetsService({
        exception,
        cardCatalog,
        cardPricingService,
        forexService,
        pricingClient,
        cardPricingRepository: repositories.cardPricingRepository,
        cardRepository: repositories.cardRepository,
        wishlistRepository: repositories.wishlistRepository,
      }),
    );
    await next();
  };
}
