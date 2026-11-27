-- CreateEnum
CREATE TYPE "CompanyVerification" AS ENUM ('unverified', 'reviewed', 'verified');

-- AlterTable
ALTER TABLE "service_categories" ADD COLUMN     "description_ar" TEXT,
ADD COLUMN     "description_en" TEXT,
ADD COLUMN     "future_name_ar" TEXT,
ADD COLUMN     "future_name_en" TEXT,
ADD COLUMN     "future_phase" TEXT,
ADD COLUMN     "slug" TEXT,
ADD COLUMN     "type" TEXT;

-- AlterTable
ALTER TABLE "User" ADD COLUMN     "directoryReviewer" BOOLEAN NOT NULL DEFAULT false;

-- CreateTable
CREATE TABLE "Sector" (
    "id" VARCHAR(6) NOT NULL,
    "nameAr" VARCHAR(200) NOT NULL,
    "nameEn" VARCHAR(200) NOT NULL,
    "descriptionAr" TEXT NOT NULL,
    "descriptionEn" TEXT NOT NULL,

    CONSTRAINT "Sector_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "Country" (
    "code" VARCHAR(2) NOT NULL,
    "nameAr" VARCHAR(200) NOT NULL,
    "nameEn" VARCHAR(200) NOT NULL,
    "published" BOOLEAN NOT NULL DEFAULT false,

    CONSTRAINT "Country_pkey" PRIMARY KEY ("code")
);

-- CreateTable
CREATE TABLE "Product" (
    "id" UUID NOT NULL,
    "slug" VARCHAR(120) NOT NULL,
    "nameAr" VARCHAR(200) NOT NULL,
    "nameEn" VARCHAR(200) NOT NULL,
    "aliases" TEXT[] DEFAULT ARRAY[]::TEXT[],
    "published" BOOLEAN NOT NULL DEFAULT false,
    "source" TEXT NOT NULL,
    "sourceReference" TEXT NOT NULL,
    "reviewedAt" DATE,
    "parentId" UUID,

    CONSTRAINT "Product_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "HsCode" (
    "id" UUID NOT NULL,
    "system" VARCHAR(60) NOT NULL,
    "edition" VARCHAR(40) NOT NULL,
    "countryCode" VARCHAR(2) NOT NULL,
    "code" VARCHAR(12) NOT NULL,
    "nameAr" VARCHAR(200) NOT NULL,
    "nameEn" VARCHAR(200) NOT NULL,
    "effectiveFrom" DATE NOT NULL,
    "effectiveUntil" DATE,
    "source" TEXT NOT NULL,
    "sourceReference" TEXT NOT NULL,
    "published" BOOLEAN NOT NULL DEFAULT false,

    CONSTRAINT "HsCode_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "ProductHsClassification" (
    "productId" UUID NOT NULL,
    "hsCodeId" UUID NOT NULL,
    "sourceReference" TEXT NOT NULL,
    "reviewedAt" DATE,
    "confirmed" BOOLEAN NOT NULL DEFAULT false,

    CONSTRAINT "ProductHsClassification_pkey" PRIMARY KEY ("productId","hsCodeId")
);

-- CreateTable
CREATE TABLE "Company" (
    "id" UUID NOT NULL,
    "organizationId" UUID NOT NULL,
    "countryCode" VARCHAR(2) NOT NULL,
    "nameAr" VARCHAR(200) NOT NULL,
    "nameEn" VARCHAR(200) NOT NULL,
    "normalizedName" VARCHAR(200) NOT NULL,
    "registrationId" VARCHAR(120),
    "activityAr" TEXT NOT NULL,
    "activityEn" TEXT NOT NULL,
    "source" TEXT NOT NULL,
    "sourceReference" TEXT NOT NULL,
    "reviewStatus" "CompanyVerification" NOT NULL DEFAULT 'unverified',
    "reviewedAt" DATE,
    "reviewedBy" UUID,
    "publicReviewReference" TEXT,
    "published" BOOLEAN NOT NULL DEFAULT false,
    "revision" INTEGER NOT NULL DEFAULT 1,

    CONSTRAINT "Company_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "Branch" (
    "id" UUID NOT NULL,
    "companyId" UUID NOT NULL,
    "countryCode" VARCHAR(2) NOT NULL,
    "branchKey" VARCHAR(100) NOT NULL,
    "nameAr" VARCHAR(200) NOT NULL,
    "nameEn" VARCHAR(200) NOT NULL,
    "cityAr" VARCHAR(200) NOT NULL,
    "cityEn" VARCHAR(200) NOT NULL,
    "sourceReference" TEXT NOT NULL,

    CONSTRAINT "Branch_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "TradeEvidence" (
    "id" UUID NOT NULL,
    "companyId" UUID NOT NULL,
    "productId" UUID NOT NULL,
    "originCode" VARCHAR(2) NOT NULL,
    "destinationCode" VARCHAR(2) NOT NULL,
    "observedOn" DATE NOT NULL,
    "source" TEXT NOT NULL,
    "sourceReference" VARCHAR(300) NOT NULL,
    "reviewedAt" DATE,

    CONSTRAINT "TradeEvidence_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "_ProductToSector" (
    "A" UUID NOT NULL,
    "B" VARCHAR(6) NOT NULL,

    CONSTRAINT "_ProductToSector_AB_pkey" PRIMARY KEY ("A","B")
);

-- CreateTable
CREATE TABLE "_CompanyToSector" (
    "A" UUID NOT NULL,
    "B" VARCHAR(6) NOT NULL,

    CONSTRAINT "_CompanyToSector_AB_pkey" PRIMARY KEY ("A","B")
);

-- CreateTable
CREATE TABLE "_CompanyToServiceCategory" (
    "A" UUID NOT NULL,
    "B" VARCHAR(6) NOT NULL,

    CONSTRAINT "_CompanyToServiceCategory_AB_pkey" PRIMARY KEY ("A","B")
);

-- CreateTable
CREATE TABLE "_CompanyToProduct" (
    "A" UUID NOT NULL,
    "B" UUID NOT NULL,

    CONSTRAINT "_CompanyToProduct_AB_pkey" PRIMARY KEY ("A","B")
);

-- CreateIndex
CREATE UNIQUE INDEX "Product_slug_key" ON "Product"("slug");

-- CreateIndex
CREATE INDEX "Product_parentId_idx" ON "Product"("parentId");

-- CreateIndex
CREATE INDEX "Product_published_id_idx" ON "Product"("published", "id");

-- CreateIndex
CREATE INDEX "HsCode_countryCode_code_idx" ON "HsCode"("countryCode", "code");

-- CreateIndex
CREATE INDEX "HsCode_published_id_idx" ON "HsCode"("published", "id");

-- CreateIndex
CREATE UNIQUE INDEX "HsCode_system_edition_countryCode_code_effectiveFrom_key" ON "HsCode"("system", "edition", "countryCode", "code", "effectiveFrom");

-- CreateIndex
CREATE INDEX "ProductHsClassification_hsCodeId_idx" ON "ProductHsClassification"("hsCodeId");

-- CreateIndex
CREATE INDEX "Company_organizationId_id_idx" ON "Company"("organizationId", "id");

-- CreateIndex
CREATE INDEX "Company_published_id_idx" ON "Company"("published", "id");

-- CreateIndex
CREATE UNIQUE INDEX "Company_countryCode_normalizedName_key" ON "Company"("countryCode", "normalizedName");

-- CreateIndex
CREATE UNIQUE INDEX "Company_countryCode_registrationId_key" ON "Company"("countryCode", "registrationId");

-- CreateIndex
CREATE INDEX "Branch_countryCode_idx" ON "Branch"("countryCode");

-- CreateIndex
CREATE UNIQUE INDEX "Branch_companyId_branchKey_key" ON "Branch"("companyId", "branchKey");

-- CreateIndex
CREATE INDEX "TradeEvidence_productId_originCode_destinationCode_idx" ON "TradeEvidence"("productId", "originCode", "destinationCode");

-- CreateIndex
CREATE UNIQUE INDEX "trade_evidence_identity" ON "TradeEvidence"("companyId", "productId", "originCode", "destinationCode", "observedOn", "sourceReference");

-- CreateIndex
CREATE INDEX "_ProductToSector_B_index" ON "_ProductToSector"("B");

-- CreateIndex
CREATE INDEX "_CompanyToSector_B_index" ON "_CompanyToSector"("B");

-- CreateIndex
CREATE INDEX "_CompanyToServiceCategory_B_index" ON "_CompanyToServiceCategory"("B");

-- CreateIndex
CREATE INDEX "_CompanyToProduct_B_index" ON "_CompanyToProduct"("B");

-- CreateIndex
CREATE UNIQUE INDEX "service_categories_slug_key" ON "service_categories"("slug");

-- AddForeignKey
ALTER TABLE "Product" ADD CONSTRAINT "Product_parentId_fkey" FOREIGN KEY ("parentId") REFERENCES "Product"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "HsCode" ADD CONSTRAINT "HsCode_countryCode_fkey" FOREIGN KEY ("countryCode") REFERENCES "Country"("code") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ProductHsClassification" ADD CONSTRAINT "ProductHsClassification_productId_fkey" FOREIGN KEY ("productId") REFERENCES "Product"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "ProductHsClassification" ADD CONSTRAINT "ProductHsClassification_hsCodeId_fkey" FOREIGN KEY ("hsCodeId") REFERENCES "HsCode"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "Company" ADD CONSTRAINT "Company_organizationId_fkey" FOREIGN KEY ("organizationId") REFERENCES "Organization"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "Company" ADD CONSTRAINT "Company_countryCode_fkey" FOREIGN KEY ("countryCode") REFERENCES "Country"("code") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "Branch" ADD CONSTRAINT "Branch_companyId_fkey" FOREIGN KEY ("companyId") REFERENCES "Company"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "Branch" ADD CONSTRAINT "Branch_countryCode_fkey" FOREIGN KEY ("countryCode") REFERENCES "Country"("code") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "TradeEvidence" ADD CONSTRAINT "TradeEvidence_companyId_fkey" FOREIGN KEY ("companyId") REFERENCES "Company"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "TradeEvidence" ADD CONSTRAINT "TradeEvidence_productId_fkey" FOREIGN KEY ("productId") REFERENCES "Product"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "TradeEvidence" ADD CONSTRAINT "TradeEvidence_originCode_fkey" FOREIGN KEY ("originCode") REFERENCES "Country"("code") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "TradeEvidence" ADD CONSTRAINT "TradeEvidence_destinationCode_fkey" FOREIGN KEY ("destinationCode") REFERENCES "Country"("code") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "_ProductToSector" ADD CONSTRAINT "_ProductToSector_A_fkey" FOREIGN KEY ("A") REFERENCES "Product"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "_ProductToSector" ADD CONSTRAINT "_ProductToSector_B_fkey" FOREIGN KEY ("B") REFERENCES "Sector"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "_CompanyToSector" ADD CONSTRAINT "_CompanyToSector_A_fkey" FOREIGN KEY ("A") REFERENCES "Company"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "_CompanyToSector" ADD CONSTRAINT "_CompanyToSector_B_fkey" FOREIGN KEY ("B") REFERENCES "Sector"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "_CompanyToServiceCategory" ADD CONSTRAINT "_CompanyToServiceCategory_A_fkey" FOREIGN KEY ("A") REFERENCES "Company"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "_CompanyToServiceCategory" ADD CONSTRAINT "_CompanyToServiceCategory_B_fkey" FOREIGN KEY ("B") REFERENCES "service_categories"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "_CompanyToProduct" ADD CONSTRAINT "_CompanyToProduct_A_fkey" FOREIGN KEY ("A") REFERENCES "Company"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "_CompanyToProduct" ADD CONSTRAINT "_CompanyToProduct_B_fkey" FOREIGN KEY ("B") REFERENCES "Product"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- Canonical V4 section 5 and 6 taxonomy with existing English translations.
INSERT INTO "service_categories" ("id", "name_ar", "name_en", "slug", "description_ar", "description_en", "type", "future_name_ar", "future_name_en", "future_phase", "published") VALUES
('CAT-01', 'المستوردون', 'Importers', 'importers', 'بحث منتج ودولة وقطاع؛ تمييز مشترٍ محتمل عن مستورد مثبت من بلد بعينه؛ مصدر لكل ادعاء', 'Search by product, country and sector. Distinguish potential buyers from documented importers from a given country, with a source for each claim.', 'directory', NULL, NULL, NULL, TRUE),
('CAT-02', 'المصدرون', 'Exporters', 'exporters', 'ملفات شركات ومنتجات ومواصفات وأسواق؛ ربط بقطاعات متعددة؛ تواصل وفق الخصوصية', 'Company and product profiles, specifications and markets. Support multiple sectors and respect contact privacy.', 'directory', NULL, NULL, NULL, TRUE),
('CAT-03', 'السيارات والمركبات', 'Cars and Vehicles', 'cars-and-vehicles', 'ملاكي وكهرباء وهجين وتجاري وشاحنات وأوناش وجرارات زراعية ومعدات وموتوسيكلات؛ مسارات شخصي وتجاري ومؤقت ومبادرات موثقة', 'Passenger, electric, hybrid and commercial vehicles, trucks, cranes, agricultural tractors, equipment and motorcycles. Cover personal, commercial and temporary import pathways and documented initiatives.', 'journey', 'حاسبة استيراد المركبات', 'Vehicle import calculator', 'p2', TRUE),
('CAT-04', 'التأمين', 'Insurance', 'insurance', 'جهات ونطاق جغرافي وتغطية مستندة إلى مصدر؛ طلب عرض؛ لا وصف شحنة بأنها مؤمنة دون وثيقة', 'Providers, geographic scope and source-backed coverage. Quote requests require a provider, and insured status requires a policy.', 'directory', NULL, NULL, NULL, TRUE),
('CAT-05', 'الفحص والمتابعة والجودة', 'Inspection, Monitoring and Quality', 'inspection-monitoring-and-quality', 'جهات وخدمات وشهادات وصلاحية بياناتها؛ التفريق بين فحص واعتماد وشهادة', 'Providers, services, certificates and data validity. Distinguish inspection, accreditation and certification.', 'directory', NULL, NULL, NULL, TRUE),
('CAT-06', 'الهيئات الداعمة للمصدرين', 'Exporter Support Organizations', 'exporter-support-organizations', 'مجالس وهيئات وغرف وتمويل ودعم وشهادات؛ شروط وروابط رسمية ومراجعة دورية', 'Councils, authorities, chambers, funding, support and certificates. Include eligibility, official links and periodic review.', 'directory', NULL, NULL, NULL, TRUE),
('CAT-07', 'الساحات والمخازن الجمركية', 'Customs Yards and Warehouses', 'customs-yards-and-warehouses', 'الموقع ونوع الترخيص والخدمات والجهة المشغلة؛ يشمل روابط مخازن عامة وحرة وجافة؛ لا سعة حية مفترضة', 'Location, license type, services and operator. Include links for public, free-zone and dry warehouses. Live capacity requires a source.', 'directory', NULL, NULL, NULL, TRUE),
('CAT-08', 'النقل الداخلي', 'Domestic Transport', 'domestic-transport', 'معدات وتغطية واستلام وتسليم ونقل مبرد وثقيل؛ تختلف عن مسارات النقل الدولي بالقسم 11', 'Equipment, coverage, pickup, delivery, refrigerated and heavy haulage. International routes belong to CAT-11.', 'directory', NULL, NULL, NULL, TRUE),
('CAT-09', 'الخطوط الملاحية والسفن', 'Shipping Lines and Vessels', 'shipping-lines-and-vessels', 'دليل خط ووكيل وموانئ؛ فرع وساطة وتأجير سفن وبضائع صب؛ الجداول من مصدر مؤرخ', 'Shipping lines, agents and ports. Cover ship brokerage, chartering and bulk cargo. Schedules require a dated source.', 'directory', 'جداول الملاحة', 'Shipping schedules', 'p3', TRUE),
('CAT-10', 'شركات الطيران والشحن الجوي', 'Airlines and Air Cargo', 'airlines-and-air-cargo', 'شركات و GSA ومناولة وتأجير طائرات شحن؛ البحث العام مفتوح والوظائف المهنية الحساسة بصلاحيات', 'Airlines, general sales agents, handling and cargo aircraft chartering. Public search and permission-controlled professional functions.', 'directory', 'تكامل الشحن الجوي', 'Air cargo integration', 'p3', TRUE),
('CAT-11', 'النقل البري الدولي', 'International Road Transport', 'international-road-transport', 'مسارات وحدود ومعدات وخدمات وطلبات أسعار؛ مرشحات تبريد و FTL و LTL', 'Routes, borders, equipment, services and quote requests. Filters cover refrigerated, full truckload and less than truckload.', 'directory', NULL, NULL, NULL, TRUE),
('CAT-12', 'وكلاء الشحن', 'Freight Forwarders', 'freight-forwarders', 'بحري وجوي وبري ومتعدد الوسائط وتخصصات ومناطق؛ عضويات وتراخيص بأدلتها', 'Sea, air, road and multimodal forwarding, specialties and regions. Memberships and licenses require evidence.', 'directory', NULL, NULL, NULL, TRUE),
('CAT-13', 'الشحن السريع والبريد', 'Express Shipping and Post', 'express-shipping-and-post', 'طرود وتغطية وقيود منشورة؛ الحاسبة والتتبع حسب المزود المرخص', 'Parcels, coverage and published restrictions. Calculations and tracking depend on authorized providers.', 'directory', 'تكامل الحاسبة والتتبع', 'Calculator and tracking integration', 'p3', TRUE),
('CAT-14', 'التمثيل التجاري', 'Commercial Representation', 'commercial-representation', 'دولة وسفارة وقنصلية ومكتب تجاري ووسائل اتصال رسمية؛ ليس انتماء أو اعتمادا للمنصة', 'Countries, embassies, consulates, trade offices and official contacts. Directory inclusion conveys no affiliation or accreditation.', 'directory', NULL, NULL, NULL, TRUE),
('CAT-15', 'المعارض والفعاليات', 'Exhibitions and Events', 'exhibitions-and-events', 'تخصص وبلد ومنظم وتاريخ ومنطقة زمنية وروابط؛ تمييز مؤكد ومؤجل ومنتهي', 'Specialty, country, organizer, date, time zone and links. Distinguish confirmed, postponed and past events.', 'directory', NULL, NULL, NULL, TRUE),
('CAT-16', 'الحاويات والتحوية والرص', 'Containers, Containerization and Stowage', 'containers-containerization-and-stowage', 'معدات و CBM ووزن وقابلية رص وأبعاد أبواب؛ تصور 3D وتحسين توزيع لاحقا؛ السعة الحجمية لا تثبت صلاحية الرص', 'Equipment, volume, weight, stackability and door dimensions. 3D previews and distribution optimization come later. Volume alone cannot establish load fit.', 'tool', 'تحسين توزيع الحمولة', 'Load distribution optimization', 'p3', TRUE),
('CAT-17', 'التخليص الجمركي', 'Customs Clearance', 'customs-clearance', 'جهات وتخصصات ومنافذ وترخيص وتاريخ مراجعة؛ لا تفويض تلقائي من المنصة', 'Providers, specialties, border points, licenses and review dates. Authorization requires a separate process.', 'directory', NULL, NULL, NULL, TRUE),
('CAT-18', 'التعبئة والتغليف والمعدات المساندة', 'Packaging and Supporting Equipment', 'packaging-and-supporting-equipment', 'كراتين وطبالي وبراميل وتثبيت وتحميل وتفريغ وأجهزة تسجيل حرارة؛ مواصفات وموردون', 'Cartons, pallets, drums, securing, loading, unloading and temperature loggers. Include specifications and suppliers.', 'directory', NULL, NULL, NULL, TRUE),
('CAT-19', 'المنصات والإجراءات الجمركية', 'Customs Platforms and Procedures', 'customs-platforms-and-procedures', 'بوابات رسمية حسب الدولة والعملية وروابط وإرشاد؛ API فقط إذا متاح ومصرح', 'Official portals by country and procedure, with links and guidance. Integrations require availability and authorization.', 'reference', NULL, NULL, NULL, TRUE),
('CAT-20', 'المستشار التجاري واللوجستي الذكي', 'Intelligent Trade and Logistics Advisor', 'intelligent-trade-and-logistics-advisor', 'بحث مرجعي موثق ومساعدة صياغة وتجهيز طلب؛ تحويل لخبير عند نقص الأدلة', 'Source-backed reference search and help drafting and preparing requests. Refer to an expert when evidence is insufficient.', 'tool', 'المساعدة بالذكاء الاصطناعي', 'AI assistance', 'p2', TRUE),
('CAT-21', 'الأمتعة الشخصية والانتقال', 'Personal Baggage and Relocation', 'personal-baggage-and-relocation', 'أمتعة ومسافرون ونقل مقتنيات؛ قواعد حسب الدولة والتاريخ؛ النقد والمحظورات من مرجع رسمي', 'Baggage, travelers and moving belongings. Rules depend on country and date, with official references for cash and prohibited items.', 'journey', NULL, NULL, NULL, TRUE),
('CAT-22', 'الاستيراد الخاص والشحنات غير النمطية', 'Special Imports and Non-Standard Shipments', 'special-imports-and-non-standard-shipments', 'مؤقت ومشروعات ومعارض ومعدات كبيرة وحالات تتطلب مراجعة؛ الاسم لا يحدد معاملة جمركية تلقائية', 'Temporary imports, projects, exhibitions, oversized equipment and cases needing review. Customs treatment requires individual assessment.', 'journey', 'مسار الاستيراد الخاص', 'Special import workflow', 'p2', TRUE),
('CAT-23', 'الاستيراد الشخصي والتجارة الإلكترونية', 'Personal Imports and E-Commerce', 'personal-imports-and-e-commerce', 'خطوات ووثائق وحدود منشورة حسب الوجهة؛ تمييز التجاري عن الشخصي دون وعود إعفاء', 'Published steps, documents and limits by destination. Distinguish commercial and personal imports without promising exemptions.', 'journey', NULL, NULL, NULL, TRUE),
('CAT-24', 'الوظائف والخبرات', 'Jobs and Expertise', 'jobs-and-expertise', 'مدخل بدور على شغل ومدخل بطلب موظفين؛ مبيعات وتشغيل وتخليص وسائقون ومخازن ومحاسبة وترجمة وقانون وتقنية', 'Paths for job seekers and employers. Cover sales, operations, clearance, drivers, warehousing, accounting, translation, law and technology.', 'journey', NULL, NULL, NULL, TRUE),
('CAT-25', 'التوقيت والاجتماعات', 'Time and Meetings', 'time-and-meetings', 'ساعات مدن وتداخل العمل وتوقيت صيفي؛ مواعيد بروابط اجتماعات لاحقا', 'City clocks, overlapping work hours and daylight saving time. Meeting links and scheduling are future capabilities.', 'tool', 'تقويم الاجتماعات', 'Meeting calendar', 'p2', TRUE),
('CAT-26', 'العملات والمعلومات المالية', 'Currencies and Financial Information', 'currencies-and-financial-information', 'تحويل مؤرخ بمصدر؛ تمييز مرجعي عن سعر بنك وتنفيذ؛ المعادن امتداد اختياري', 'Dated conversions with a source. Distinguish reference values, bank rates and transaction rates. Metals are optional.', 'tool', NULL, NULL, NULL, TRUE),
('CAT-27', 'تكلفة الشحن وطلبات الأسعار', 'Shipping Costs and Quote Requests', 'shipping-costs-and-quote-requests', 'FCL و LCL وجوي وبري وسيارات؛ حاسبة مدخلات ثم تقدير موثق أو RFQ؛ مقارنة نطاقات متكافئة', 'Full and less-than-container loads, air, road and vehicles. Shipment inputs support a documented estimate or quote request. Compare like scopes.', 'tool', 'تقدير تكلفة الشحن', 'Shipping cost estimation', 'p2', TRUE),
('CAT-28', 'شروط التجارة وطرق السداد', 'Trade Terms and Payment Methods', 'trade-terms-and-payment-methods', 'Incoterms ومكان مسمى وإصدار، و L/C و CAD والتحصيل والتحويل؛ شرح أصلي وروابط مع احترام الحقوق', 'Incoterms with a named place and edition, plus letters of credit, cash against documents, collection and transfers. Provide original explanations and rights-respecting links.', 'reference', NULL, NULL, NULL, TRUE),
('CAT-29', 'تتبع الشحنات والحاويات', 'Shipment and Container Tracking', 'shipment-and-container-tracking', 'روابط جهات أصلية ثم تكامل مصرح؛ حاوية وبوليصة و AWB وطرود؛ آخر حدث ومصدر ووقت', 'Original provider links and authorized integrations for containers, bills of lading, air waybills and parcels. Show the latest event, source and time.', 'tool', 'تكامل التتبع', 'Tracking integration', 'p3', TRUE),
('CAT-30', 'البصمة الكربونية و CBAM', 'Carbon Footprint and CBAM', 'carbon-footprint-and-cbam', 'فصل انبعاثات النقل عن الانبعاثات المضمنة للسلع؛ مصدر ومنهج وفترة وحدود؛ لا إقرار امتثال آلي', 'Distinguish transport emissions from embedded goods emissions. Record source, methodology, period and boundaries. Compliance claims require assessment.', 'tool', 'حساب الانبعاثات', 'Emissions calculation', 'p2', TRUE),
('CAT-31', 'الجمارك والضرائب والتكلفة الواصلة', 'Customs, Taxes and Landed Cost', 'customs-taxes-and-landed-cost', 'سلع وسيارات حسب الدولة والتصنيف والمنشأ والتقييم والتاريخ؛ حساب جزئي صريح عند نقص البيانات', 'Goods and vehicles by country, classification, origin, valuation and date. Clearly label any partial calculation when inputs are missing.', 'tool', 'قواعد حساب الجمارك والضرائب والتكلفة الواصلة', 'Customs, tax and landed-cost calculation rules', 'p2', TRUE),
('CAT-32', 'فرص التصدير وطلبات الشراء والأسواق', 'Export Opportunities, Purchase Requests and Markets', 'export-opportunities-purchase-requests-and-markets', 'فرص مؤرخة وموثقة وطلبات أعضاء موسومة ومطابقة منتج ودولة؛ انتهاء وصلاحية مصدر', 'Dated, documented opportunities and labeled member requests. Match products and countries and show expiration and source validity.', 'directory', NULL, NULL, NULL, TRUE),
('CAT-33', 'البضائع الخطرة والشحنات الخاصة', 'Dangerous Goods and Special Shipments', 'dangerous-goods-and-special-shipments', 'مرجع UN وتصنيف ومخاطر و SDS وحيوانات حية وقابل للتلف حسب تخصص مستقل؛ مراجعة بشرية؛ لا تصريح شحن', 'UN reference, classification, risks and safety data sheets. Treat live animals and perishables as separate specialties. Human review is required for shipment decisions.', 'reference', 'محرك البضائع الخطرة المرخّص', 'Licensed dangerous-goods engine', 'p3', TRUE),
('CAT-34', 'سلسلة التبريد وحرارة البضائع', 'Cold Chain and Cargo Temperature', 'cold-chain-and-cargo-temperature', 'مخازن ونقل ومعدات ومتطلبات سلعة و SOP؛ فروق setpoint وحرارة المنتج؛ تسجيل حرارة بتكامل لاحق', 'Warehouses, transport, equipment, commodity requirements and procedures. Distinguish setpoint and product temperature. Temperature logging requires future integration.', 'directory', 'تكامل أجهزة تسجيل الحرارة', 'Temperature logger integration', 'p3', TRUE),
('CAT-35', 'الأكاديمية والمكتبة والاستشارات', 'Academy, Library and Consulting', 'academy-library-and-consulting', 'تعليم مجاني وسلاسل ومصطلحات ومستندات تدريبية وخبراء؛ ربط قناة المالك بعد تأكيد الرابط', 'Free learning, series, terminology, training documents and experts. Link the owner’s channel once confirmed.', 'reference', NULL, NULL, NULL, TRUE)
ON CONFLICT ("id") DO UPDATE SET
"name_ar" = EXCLUDED."name_ar",
"name_en" = EXCLUDED."name_en",
"slug" = EXCLUDED."slug",
"description_ar" = EXCLUDED."description_ar",
"description_en" = EXCLUDED."description_en",
"type" = EXCLUDED."type",
"future_name_ar" = EXCLUDED."future_name_ar",
"future_name_en" = EXCLUDED."future_name_en",
"future_phase" = EXCLUDED."future_phase",
"published" = EXCLUDED."published";
INSERT INTO "Sector" ("id", "nameAr", "nameEn", "descriptionAr", "descriptionEn") VALUES
('SEC-01', 'الأغذية والحاصلات الزراعية', 'Food & agricultural produce', 'الحاصلات الزراعية والمنتجات الغذائية المخصصة للتجارة.', 'Agricultural produce and food products for trade.'),
('SEC-02', 'المنسوجات والملابس والجلود', 'Textiles, clothing & leather', 'المنسوجات والملابس والمنتجات الجلدية.', 'Textile materials, clothing, and leather goods.'),
('SEC-03', 'الكيماويات والأسمدة', 'Chemicals & fertilizers', 'المنتجات الكيميائية والأسمدة للتوريد التجاري.', 'Chemical products and fertilizers for commercial supply.'),
('SEC-04', 'مواد البناء والمعادن', 'Building materials & metals', 'مواد البناء والمنتجات المعدنية.', 'Construction materials and metal products.'),
('SEC-05', 'الصناعات الهندسية والإلكترونية والأجهزة المنزلية', 'Engineering, electronics & household appliances', 'المنتجات الهندسية والإلكترونية والأجهزة المنزلية.', 'Engineering goods, electronics, and home appliances.'),
('SEC-06', 'الأدوية والمستلزمات الطبية', 'Medicines & medical supplies', 'الأدوية والمستلزمات المخصصة للاستخدام الطبي.', 'Medicines and supplies intended for medical use.'),
('SEC-07', 'الحرف اليدوية والمنتجات التراثية', 'Handicrafts & heritage products', 'الحرف اليدوية والمنتجات المرتبطة بالتراث الثقافي.', 'Handmade crafts and products connected to cultural heritage.'),
('SEC-08', 'الأثاث والصناعات الخشبية', 'Furniture & wood products', 'الأثاث والمنتجات المصنوعة من الخشب.', 'Furniture and goods made from wood.');

ALTER TABLE "Sector" ADD CONSTRAINT "sector_v4_id" CHECK ("id" ~ '^SEC-0[1-8]$');
ALTER TABLE "Country" ADD CONSTRAINT "country_code" CHECK ("code" ~ '^[A-Z]{2}$');
ALTER TABLE "HsCode" ADD CONSTRAINT "hs_dates" CHECK ("effectiveUntil" IS NULL OR "effectiveFrom" <= "effectiveUntil"), ADD CONSTRAINT "hs_code_digits" CHECK ("code" ~ '^[0-9]{2}([0-9]{2}){0,5}$');
ALTER TABLE "Product" ADD CONSTRAINT "product_parent_distinct" CHECK ("id" <> "parentId");
ALTER TABLE "ProductHsClassification" ADD CONSTRAINT "classification_review" CHECK (NOT "confirmed" OR "reviewedAt" IS NOT NULL);
ALTER TABLE "Company" ADD CONSTRAINT "company_review" CHECK (("reviewStatus" = 'unverified' AND NOT "published") OR ("reviewStatus" <> 'unverified' AND "reviewedAt" IS NOT NULL AND "reviewedBy" IS NOT NULL AND "publicReviewReference" IS NOT NULL AND length(btrim("publicReviewReference")) > 0)), ADD CONSTRAINT "company_provenance" CHECK (length(btrim("source")) > 0 AND length(btrim("sourceReference")) > 0 AND length(btrim("normalizedName")) > 0);
ALTER TABLE "TradeEvidence" ADD CONSTRAINT "different_trade_countries" CHECK ("originCode" <> "destinationCode"), ADD CONSTRAINT "trade_provenance" CHECK (length(btrim("source")) > 0 AND length(btrim("sourceReference")) > 0);
