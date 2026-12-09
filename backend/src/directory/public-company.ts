import type { Prisma } from '../generated/prisma/client';

export const publicCompanyEligibility = {
  published: true,
  suspendedAt: null,
  country: { published: true },
  AND: [{ OR: [{ importBatchId: null }, { importBatch: { status: 'approved', allowPublication: true } }] }],
  organization: {
    OR: [
      { commercialProfile: null },
      { commercialProfile: { is: {
        role: { not: 'importer' },
        OR: [{ secondaryRole: null }, { secondaryRole: { not: 'importer' } }],
      } } },
    ],
  },
} satisfies Prisma.CompanyWhereInput;
