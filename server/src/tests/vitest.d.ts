import 'vitest';

interface TestObjectStorageConnection {
  endpoint: string;
  accessKeyId: string;
  secretAccessKey: string;
  region: string;
}

declare module 'vitest' {
  interface ProvidedContext {
    databaseUrl: string;
    objectStorage: TestObjectStorageConnection;
  }
}
