import Foundation
import KamaalLogger
import OpenAPIRuntime
import TCGUtils

public enum CollectionsError: LocalizedError, Equatable, Sendable {
    case unauthorized
    case notFound
    case collectionNotFound
    case conflict
    case validation([TCGClientValidationIssue])
    case requestTooLarge
    case busy
    case timedOut
    case unavailable

    public var errorDescription: String? {
        switch self {
        case .unauthorized: String(localized: "Sign in again to manage your collections.", bundle: .module)
        case .notFound, .collectionNotFound:
            String(localized: "This collection or card is no longer available.", bundle: .module)
        case .conflict:
            String(
                localized: "Your collection changed or there are not enough unplaced copies. Refresh and try again.",
                bundle: .module
            )
        case .validation: String(localized: "Check the collection details and try again.", bundle: .module)
        case .requestTooLarge:
            String(
                localized:
                    "This collection request exceeds the server limits. Ask your server administrator to increase them.",
                bundle: .module
            )
        case .busy:
            String(localized: "Another collection operation is in progress. Please try again shortly.", bundle: .module)
        case .timedOut:
            String(localized: "The collection operation took too long. Please try again.", bundle: .module)
        case .unavailable:
            String(localized: "Couldn’t save or load your collection. Please try again.", bundle: .module)
        }
    }
}

public protocol TCGCollectionsClient: Sendable {
    func list() async -> Result<[CardCollectionSummary], CollectionsError>

    func get(id: UUID, includeLayout: Bool) async -> Result<CardBinderCollection, CollectionsError>

    func createDisplay(name: String, columns: Int, rows: Int, page: BinderPage) async
        -> Result<CardBinderCollection, CollectionsError>

    func saveSlot(collectionID: UUID, pageID: UUID, revision: Int, slot: BinderSlot) async
        -> Result<CardBinderCollection, CollectionsError>

    func get(id: UUID) async -> Result<CardBinderCollection, CollectionsError>

    func create(name: String) async -> Result<CardBinderCollection, CollectionsError>

    func update(_ collection: CardBinderCollection) async -> Result<CardBinderCollection, CollectionsError>

    func save(_ collection: CardBinderCollection) async -> Result<CardBinderCollection, CollectionsError>

    func save(_ payload: SaveBinderLayoutPayload) async -> Result<CardBinderCollection, CollectionsError>

    func delete(id: UUID) async -> Result<Void, CollectionsError>

    func page(collectionID: UUID, pageID: UUID) async -> Result<BinderPageCards, CollectionsError>

    func export(ids: [UUID]?) async -> Result<CollectionBackup, CollectionsError>

    func preview(_ backup: CollectionBackup) async -> Result<CollectionBackupPreview, CollectionsError>

    func importBackup(_ backup: CollectionBackup) async -> Result<ImportCollectionBackupResult, CollectionsError>
}

extension TCGCollectionsClient {
    public func get(id: UUID, includeLayout: Bool) async -> Result<CardBinderCollection, CollectionsError> {
        await get(id: id)
    }

    public func createDisplay(name: String, columns: Int, rows: Int, page: BinderPage) async
        -> Result<CardBinderCollection, CollectionsError>
    {
        .failure(.unavailable)
    }

    public func saveSlot(collectionID: UUID, pageID: UUID, revision: Int, slot: BinderSlot) async
        -> Result<CardBinderCollection, CollectionsError>
    {
        .failure(.unavailable)
    }
}

public enum CollectionBackupCodingError: Error, Sendable {
    case encodingFailed(cause: any Error)
    case decodingFailed(cause: any Error)
}

public enum CollectionBackupCoding {
    public static func encode(_ backup: CollectionBackup) -> Result<Data, CollectionBackupCodingError> {
        let encoder = encoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do { return .success(try encoder.encode(backup)) } catch { return .failure(.encodingFailed(cause: error)) }
    }

    public static func decode(_ data: Data) -> Result<CollectionBackup, CollectionBackupCodingError> {
        do { return .success(try decoder().decode(CollectionBackup.self, from: data)) } catch {
            return .failure(.decodingFailed(cause: error))
        }
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            var container = encoder.singleValueContainer()
            try container.encode(formatter.string(from: date))
        }
        return encoder
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: value) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: value) { return date }
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Invalid backup date")
            )
        }
        return decoder
    }
}

struct TCGCollectionsClientImpl: TCGCollectionsClient {
    let client: Client

    func list() async -> Result<[CardCollectionSummary], CollectionsError> {
        let output: Operations.GetAppApiCollections.Output
        do {
            output = try await client.getAppApiCollections()
        } catch { return .failure(.unavailable) }

        switch output {
        case .ok(let response):
            do {
                let value = try response.body.json
                return ResultMapping.map(value.collections, transform: CollectionMapper.makeSummary)
                    .mapError { _ in .unavailable }
            } catch {
                return .failure(.unavailable)
            }
        case .badRequest(let response):
            return .failure(.validation(TCGClientValidationErrorParser.parseIssues(from: try? response.body.json)))
        case .unauthorized: return .failure(.unauthorized)
        case .notFound: return .failure(.notFound)
        case .conflict: return .failure(.conflict)
        case .contentTooLarge: return .failure(.requestTooLarge)
        case .requestTimeout: return .failure(.timedOut)
        case .tooManyRequests: return .failure(.busy)
        case .serviceUnavailable(let response):
            return .failure(Self.serviceError(code: (try? response.body.json)?.code))
        case .internalServerError, .undocumented: return .failure(.unavailable)
        }
    }

    func get(id: UUID) async -> Result<CardBinderCollection, CollectionsError> {
        await get(id: id, includeLayout: true)
    }

    func get(id: UUID, includeLayout: Bool) async -> Result<CardBinderCollection, CollectionsError> {
        let output: Operations.GetAppApiCollectionsCollectionId.Output
        do {
            output = try await client.getAppApiCollectionsCollectionId(
                path: .init(collectionId: UUIDCoding.encode(id)),
                query: .init(includeLayout: includeLayout ? nil : ._false)
            )
        } catch { return .failure(.unavailable) }

        switch output {
        case .ok(let response):
            do {
                return CollectionMapper.makeCollection(try response.body.json)
                    .mapError { _ in .unavailable }
            } catch {
                return .failure(.unavailable)
            }
        case .badRequest(let response):
            return .failure(.validation(TCGClientValidationErrorParser.parseIssues(from: try? response.body.json)))
        case .unauthorized: return .failure(.unauthorized)
        case .notFound(let response):
            let code = (try? response.body.json)?.code
            return .failure(code == "COLLECTION_NOT_FOUND" ? .collectionNotFound : .notFound)
        case .conflict: return .failure(.conflict)
        case .contentTooLarge: return .failure(.requestTooLarge)
        case .requestTimeout: return .failure(.timedOut)
        case .tooManyRequests: return .failure(.busy)
        case .serviceUnavailable(let response):
            return .failure(Self.serviceError(code: (try? response.body.json)?.code))
        case .internalServerError, .undocumented: return .failure(.unavailable)
        }
    }

    func create(name: String) async -> Result<CardBinderCollection, CollectionsError> {
        await create(.init(name: name))
    }

    func createDisplay(name: String, columns: Int, rows: Int, page: BinderPage) async
        -> Result<CardBinderCollection, CollectionsError>
    {
        let layout = Components.Schemas.BinderLayout(
            columns: columns,
            rows: rows,
            pages: [.init(id: UUIDCoding.encode(page.id), slots: page.slots.map(CollectionMapper.makeGeneratedSlot))]
        )
        return await create(.init(name: name, kind: .display, layout: layout))
    }

    private func create(_ payload: Components.Schemas.CreateCollection) async
        -> Result<CardBinderCollection, CollectionsError>
    {
        let output: Operations.PostAppApiCollections.Output
        do {
            output = try await client.postAppApiCollections(body: .json(payload))
        } catch { return .failure(.unavailable) }

        switch output {
        case .created(let response):
            do {
                return CollectionMapper.makeCollection(try response.body.json)
                    .mapError { _ in .unavailable }
            } catch {
                return .failure(.unavailable)
            }
        case .badRequest(let response):
            return .failure(.validation(TCGClientValidationErrorParser.parseIssues(from: try? response.body.json)))
        case .unauthorized: return .failure(.unauthorized)
        case .notFound: return .failure(.notFound)
        case .conflict: return .failure(.conflict)
        case .contentTooLarge: return .failure(.requestTooLarge)
        case .requestTimeout: return .failure(.timedOut)
        case .tooManyRequests: return .failure(.busy)
        case .serviceUnavailable(let response):
            return .failure(Self.serviceError(code: (try? response.body.json)?.code))
        case .internalServerError, .undocumented: return .failure(.unavailable)
        }
    }

    func update(_ collection: CardBinderCollection) async -> Result<CardBinderCollection, CollectionsError> {
        let output: Operations.PatchAppApiCollectionsCollectionId.Output
        do {
            output = try await client.patchAppApiCollectionsCollectionId(
                path: .init(collectionId: UUIDCoding.encode(collection.id)),
                body: .json(
                    .init(
                        name: collection.name,
                        revision: collection.revision
                    )
                )
            )
        } catch { return .failure(.unavailable) }

        switch output {
        case .ok(let response):
            do {
                return CollectionMapper.makeCollection(try response.body.json)
                    .mapError { _ in .unavailable }
            } catch {
                return .failure(.unavailable)
            }
        case .badRequest(let response):
            return .failure(.validation(TCGClientValidationErrorParser.parseIssues(from: try? response.body.json)))
        case .unauthorized: return .failure(.unauthorized)
        case .notFound: return .failure(.notFound)
        case .conflict: return .failure(.conflict)
        case .contentTooLarge: return .failure(.requestTooLarge)
        case .requestTimeout: return .failure(.timedOut)
        case .tooManyRequests: return .failure(.busy)
        case .serviceUnavailable(let response):
            return .failure(Self.serviceError(code: (try? response.body.json)?.code))
        case .internalServerError, .undocumented: return .failure(.unavailable)
        }
    }

    func save(_ collection: CardBinderCollection) async -> Result<CardBinderCollection, CollectionsError> {
        await save(SaveBinderLayoutPayload(collection: collection, moveFromUnfiledCardID: nil))
    }

    func save(_ request: SaveBinderLayoutPayload) async -> Result<CardBinderCollection, CollectionsError> {
        let collection = request.collection
        let payload = CollectionMapper.makeLayout(request)
        let output: Operations.PutAppApiCollectionsCollectionIdLayout.Output
        do {
            output = try await client.putAppApiCollectionsCollectionIdLayout(
                path: .init(collectionId: UUIDCoding.encode(collection.id)),
                body: .json(payload)
            )
        } catch { return .failure(.unavailable) }

        switch output {
        case .ok(let response):
            do {
                return CollectionMapper.makeCollection(try response.body.json)
                    .mapError { _ in .unavailable }
            } catch {
                return .failure(.unavailable)
            }
        case .badRequest(let response):
            return .failure(.validation(TCGClientValidationErrorParser.parseIssues(from: try? response.body.json)))
        case .unauthorized: return .failure(.unauthorized)
        case .notFound: return .failure(.notFound)
        case .conflict: return .failure(.conflict)
        case .contentTooLarge: return .failure(.requestTooLarge)
        case .requestTimeout: return .failure(.timedOut)
        case .tooManyRequests: return .failure(.busy)
        case .serviceUnavailable(let response):
            return .failure(Self.serviceError(code: (try? response.body.json)?.code))
        case .internalServerError, .undocumented: return .failure(.unavailable)
        }
    }

    func saveSlot(collectionID: UUID, pageID: UUID, revision: Int, slot: BinderSlot) async
        -> Result<CardBinderCollection, CollectionsError>
    {
        let output: Operations.PutAppApiCollectionsCollectionIdPagesPageIdSlot.Output
        do {
            output = try await client.putAppApiCollectionsCollectionIdPagesPageIdSlot(
                path: .init(collectionId: UUIDCoding.encode(collectionID), pageId: UUIDCoding.encode(pageID)),
                body: .json(.init(revision: revision, slot: CollectionMapper.makeGeneratedSlot(slot)))
            )
        } catch { return .failure(.unavailable) }

        switch output {
        case .ok(let response):
            guard let body = try? response.body.json else { return .failure(.unavailable) }
            return CollectionMapper.makeCollection(body).mapError { _ in .unavailable }
        case .badRequest(let response):
            return .failure(.validation(TCGClientValidationErrorParser.parseIssues(from: try? response.body.json)))
        case .unauthorized: return .failure(.unauthorized)
        case .notFound: return .failure(.notFound)
        case .conflict: return .failure(.conflict)
        case .contentTooLarge: return .failure(.requestTooLarge)
        case .requestTimeout: return .failure(.timedOut)
        case .tooManyRequests: return .failure(.busy)
        case .serviceUnavailable(let response):
            return .failure(Self.serviceError(code: (try? response.body.json)?.code))
        case .internalServerError, .undocumented: return .failure(.unavailable)
        }
    }

    func delete(id: UUID) async -> Result<Void, CollectionsError> {
        let output: Operations.DeleteAppApiCollectionsCollectionId.Output
        do {
            output = try await client.deleteAppApiCollectionsCollectionId(
                path: .init(collectionId: UUIDCoding.encode(id))
            )
        } catch { return .failure(.unavailable) }

        switch output {
        case .ok(let response):
            do {
                _ = try response.body.json
                return .success(())
            } catch {
                return .failure(.unavailable)
            }
        case .badRequest(let response):
            return .failure(.validation(TCGClientValidationErrorParser.parseIssues(from: try? response.body.json)))
        case .unauthorized: return .failure(.unauthorized)
        case .notFound: return .failure(.notFound)
        case .conflict: return .failure(.conflict)
        case .contentTooLarge: return .failure(.requestTooLarge)
        case .requestTimeout: return .failure(.timedOut)
        case .tooManyRequests: return .failure(.busy)
        case .serviceUnavailable(let response):
            return .failure(Self.serviceError(code: (try? response.body.json)?.code))
        case .internalServerError, .undocumented: return .failure(.unavailable)
        }
    }

    func page(collectionID: UUID, pageID: UUID) async -> Result<BinderPageCards, CollectionsError> {
        let output: Operations.GetAppApiCollectionsCollectionIdPagesPageId.Output
        do {
            output = try await client.getAppApiCollectionsCollectionIdPagesPageId(
                path: .init(collectionId: UUIDCoding.encode(collectionID), pageId: UUIDCoding.encode(pageID))
            )
        } catch {
            RequestDiagnosticsMiddleware.processingFailure(
                error,
                operation: "collections.page",
                logger: TCGLogging.logger(from: RequestDiagnosticsMiddleware.self)
            )
            return .failure(.unavailable)
        }

        switch output {
        case .ok(let response):
            do {
                let value = try response.body.json
                return CollectionMapper.makeBinderPage(value)
                    .mapError { _ in
                        RequestDiagnosticsMiddleware.mappingFailure(
                            operation: "collections.page",
                            logger: TCGLogging.logger(from: RequestDiagnosticsMiddleware.self)
                        )
                        return .unavailable
                    }
            } catch {
                RequestDiagnosticsMiddleware.processingFailure(
                    error,
                    operation: "collections.page",
                    logger: TCGLogging.logger(from: RequestDiagnosticsMiddleware.self)
                )
                return .failure(.unavailable)
            }
        case .badRequest(let response):
            return .failure(.validation(TCGClientValidationErrorParser.parseIssues(from: try? response.body.json)))
        case .unauthorized: return .failure(.unauthorized)
        case .notFound(let response):
            let code = (try? response.body.json)?.code
            return .failure(code == "COLLECTION_NOT_FOUND" ? .collectionNotFound : .notFound)
        case .conflict: return .failure(.conflict)
        case .contentTooLarge: return .failure(.requestTooLarge)
        case .requestTimeout: return .failure(.timedOut)
        case .tooManyRequests: return .failure(.busy)
        case .serviceUnavailable(let response):
            return .failure(Self.serviceError(code: (try? response.body.json)?.code))
        case .internalServerError, .undocumented: return .failure(.unavailable)
        }
    }

    func export(ids: [UUID]?) async -> Result<CollectionBackup, CollectionsError> {
        let output: Operations.PostAppApiCollectionsExport.Output
        do {
            output = try await client.postAppApiCollectionsExport(
                body: .json(.init(collectionIds: ids?.map(UUIDCoding.encode)))
            )
        } catch { return .failure(.unavailable) }

        switch output {
        case .ok(let response):
            do {
                return CollectionMapper.makeBackup(try response.body.json)
            } catch {
                return .failure(.unavailable)
            }
        case .badRequest(let response):
            return .failure(.validation(TCGClientValidationErrorParser.parseIssues(from: try? response.body.json)))
        case .unauthorized: return .failure(.unauthorized)
        case .notFound: return .failure(.notFound)
        case .conflict: return .failure(.conflict)
        case .contentTooLarge: return .failure(.requestTooLarge)
        case .requestTimeout: return .failure(.timedOut)
        case .tooManyRequests: return .failure(.busy)
        case .serviceUnavailable(let response):
            return .failure(Self.serviceError(code: (try? response.body.json)?.code))
        case .internalServerError, .undocumented: return .failure(.unavailable)
        }
    }

    func preview(_ backup: CollectionBackup) async -> Result<CollectionBackupPreview, CollectionsError> {
        guard
            case .success(let payload) = CollectionMapper.makeGeneratedBackup(backup)
        else { return .failure(.unavailable) }
        let output: Operations.PostAppApiCollectionsImportPreview.Output
        do {
            output = try await client.postAppApiCollectionsImportPreview(
                body: .json(payload)
            )
        } catch { return .failure(.unavailable) }

        switch output {
        case .ok(let response):
            do {
                let preview = try response.body.json
                return .success(
                    CollectionBackupPreview(
                        newCollectionCount: preview.newCollectionCount,
                        updatedCollectionCount: preview.updatedCollectionCount,
                        newCardCount: preview.newCardCount,
                        updatedCardCount: preview.updatedCardCount,
                        movedCardCount: preview.movedCardCount
                    )
                )
            } catch {
                return .failure(.unavailable)
            }
        case .badRequest(let response):
            return .failure(.validation(TCGClientValidationErrorParser.parseIssues(from: try? response.body.json)))
        case .unauthorized: return .failure(.unauthorized)
        case .notFound: return .failure(.notFound)
        case .conflict: return .failure(.conflict)
        case .contentTooLarge: return .failure(.requestTooLarge)
        case .requestTimeout: return .failure(.timedOut)
        case .tooManyRequests: return .failure(.busy)
        case .serviceUnavailable(let response):
            return .failure(Self.serviceError(code: (try? response.body.json)?.code))
        case .internalServerError, .undocumented: return .failure(.unavailable)
        }
    }

    func importBackup(_ backup: CollectionBackup) async -> Result<ImportCollectionBackupResult, CollectionsError> {
        guard
            case .success(let payload) = CollectionMapper.makeGeneratedBackup(backup)
        else { return .failure(.unavailable) }
        let output: Operations.PostAppApiCollectionsImport.Output
        do {
            output = try await client.postAppApiCollectionsImport(
                body: .json(payload)
            )
        } catch { return .failure(.unavailable) }

        switch output {
        case .ok(let response):
            do {
                let result = try response.body.json
                return .success(
                    ImportCollectionBackupResult(
                        importedCount: result.importedCount,
                        updatedCount: result.updatedCount,
                        skippedCount: result.skippedCount,
                        collectionCount: result.collectionCount
                    )
                )
            } catch {
                return .failure(.unavailable)
            }
        case .badRequest(let response):
            return .failure(.validation(TCGClientValidationErrorParser.parseIssues(from: try? response.body.json)))
        case .unauthorized: return .failure(.unauthorized)
        case .notFound: return .failure(.notFound)
        case .conflict: return .failure(.conflict)
        case .contentTooLarge: return .failure(.requestTooLarge)
        case .requestTimeout: return .failure(.timedOut)
        case .tooManyRequests: return .failure(.busy)
        case .serviceUnavailable(let response):
            return .failure(Self.serviceError(code: (try? response.body.json)?.code))
        case .internalServerError, .undocumented: return .failure(.unavailable)
        }
    }

    private static func serviceError(code: String?) -> CollectionsError {
        switch code {
        case "COLLECTION_BUSY": .busy
        case "COLLECTION_OPERATION_TIMEOUT": .timedOut
        default: .unavailable
        }
    }

}
