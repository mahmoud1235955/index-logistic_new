CREATE TABLE "service_categories" (
    "id" VARCHAR(6) NOT NULL,
    "name_ar" VARCHAR(200) NOT NULL,
    "name_en" VARCHAR(200) NOT NULL,
    "published" BOOLEAN NOT NULL DEFAULT false,
    CONSTRAINT "service_categories_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "service_categories_v4_id" CHECK ("id" ~ '^CAT-(0[1-9]|[12][0-9]|3[0-5])$'),
    CONSTRAINT "service_categories_names" CHECK (
        length(btrim("name_ar")) > 0 AND length(btrim("name_en")) > 0
    )
);
