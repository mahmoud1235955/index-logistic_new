export interface Category {
  id: string;
  nameAr: string;
  nameEn: string;
}

export abstract class CategoryReader {
  abstract findPublished(after: string | undefined, take: number): Promise<Category[]>;
}

export async function listCategories(
  reader: CategoryReader,
  locale: 'ar' | 'en',
  limit: number,
  after?: string,
) {
  const rows = await reader.findPublished(after, limit + 1);
  const data = rows.slice(0, limit).map((row) => ({
    id: row.id,
    name: locale === 'ar' ? row.nameAr : row.nameEn,
  }));
  return { data, locale, nextCursor: rows.length > limit ? rows[limit - 1].id : null };
}
