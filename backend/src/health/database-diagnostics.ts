function safeCode(value: unknown): string | undefined {
  return typeof value === 'string' && /^[A-Z0-9_]{2,24}$/.test(value) ? value : undefined;
}

export function errorDiagnostics(error: unknown) {
  if (!(error instanceof Error)) return { kind: 'Unknown' };
  const details = error as Error & { code?: unknown; meta?: { driverAdapterError?: { cause?: { originalCode?: unknown } } } };
  return {
    kind: /^[A-Za-z][A-Za-z0-9]{0,55}$/.test(error.name) ? error.name : 'Error',
    code: safeCode(details.code),
    databaseCode: safeCode(details.meta?.driverAdapterError?.cause?.originalCode),
  };
}
