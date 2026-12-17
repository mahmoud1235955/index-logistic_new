import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../claims/domain/claim_repository.dart';
import '../../claims/presentation/claims_screen.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../domain/company.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../../community/domain/community_repository.dart';
import '../../access/domain/auth_repository.dart';
import '../../community/presentation/community_media_screens.dart';
import '../../journeys/domain/local_workspace.dart';
import '../../journeys/presentation/account_saved_records.dart';
import 'company_directory_facts.dart';
import 'directory_contact_screen.dart';
import 'official_website.dart';

class CompanyDetailsScreen extends StatelessWidget {
  const CompanyDetailsScreen({
    super.key,
    required this.company,
    required this.copy,
    this.sectorNames = const [],
    this.actions = const [],
    this.onProduct,
  });

  final Company company;
  final AppCopy copy;
  final List<String> sectorNames;
  final List<Widget> actions;
  final void Function(BuildContext, String)? onProduct;

  @override
  Widget build(BuildContext context) {
    final reviewedAt = company.effectiveReviewedAt;
    final source = company.effectiveDataSource;
    final community = company.id == null || company.isPublicProfile
        ? null
        : context.read<CommunityRepository?>();
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                WorkspaceHeader(
                  title: company.localizedName(copy.isArabic),
                  titleDirection: company.nameAr == null
                      ? TextDirection.ltr
                      : null,
                  icon: Icons.business_outlined,
                  description: copy.isArabic
                      ? company.businessActivityAr ?? company.businessActivity
                      : company.businessActivity,
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppTokens.white,
                    border: Border.all(color: AppTokens.line),
                    borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        company.id != null && company.isVerified
                            ? (copy.isArabic
                                  ? 'بيانات الشركة موثّقة'
                                  : 'Company information verified')
                            : copy.companyTrustLabel(company),
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: AppTokens.navy,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      _field(
                        context,
                        copy.countryLabel,
                        (copy.isArabic ? company.countryAr : company.country) ??
                            copy.unavailable,
                      ),
                      _field(
                        context,
                        copy.businessActivityLabel,
                        (copy.isArabic
                                ? company.businessActivityAr
                                : company.businessActivity) ??
                            copy.unavailable,
                      ),
                      if (company.officialWebsite case final Uri website)
                        Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                copy.local('Official website', 'الموقع الرسمي'),
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                              const SizedBox(height: 3),
                              SelectableText(
                                website.toString(),
                                textDirection: TextDirection.ltr,
                              ),
                              if (canOpenOfficialWebsite)
                                TextButton.icon(
                                  onPressed: () => openOfficialWebsite(website),
                                  icon: const Icon(Icons.open_in_new),
                                  label: Text(
                                    copy.local(
                                      'Open official website',
                                      'افتح الموقع الرسمي',
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      if (sectorNames.isNotEmpty)
                        _field(
                          context,
                          copy.local('Industry sectors', 'القطاعات الصناعية'),
                          sectorNames.join(' · '),
                        ),
                      if (company.products.isEmpty)
                        _field(
                          context,
                          copy.productCategoryLabel,
                          (copy.isArabic ? company.productCategoryAr : null) ??
                              company.productCategory ??
                              copy.unavailable,
                        ),
                      _field(
                        context,
                        copy.lastReviewedLabel,
                        reviewedAt == null
                            ? copy.unavailable
                            : '${reviewedAt.year.toString().padLeft(4, '0')}-'
                                  '${reviewedAt.month.toString().padLeft(2, '0')}-'
                                  '${reviewedAt.day.toString().padLeft(2, '0')}',
                      ),
                      _field(
                        context,
                        copy.primaryDataSourceLabel,
                        source ?? copy.unavailable,
                      ),
                      for (final product in company.products)
                        if (onProduct == null)
                          Text(copy.local(product.nameEn, product.nameAr))
                        else
                          WorkspaceLink(
                            label: copy.local(product.nameEn, product.nameAr),
                            onTap: () => onProduct!(context, product.id),
                          ),
                      if (company.products.isNotEmpty)
                        ExpansionTile(
                          title: Text(
                            copy.local(
                              'Product sources and review',
                              'مصادر المنتجات ومراجعتها',
                            ),
                          ),
                          children: [
                            for (final product in company.products)
                              CompanyProductProvenance(
                                product: product,
                                copy: copy,
                              ),
                            LabelValue(
                              copy.local(
                                'Independent evidence for the company–product link',
                                'الدليل المستقل على ارتباط الشركة بالمنتج',
                              ),
                              copy.unavailable,
                            ),
                          ],
                        ),
                      if (company.isVerified)
                        _field(
                          context,
                          copy.isArabic
                              ? 'مرجع التحقق المنشور'
                              : 'Public verification reference',
                          company.verificationEvidence!.reference,
                        ),
                      const SizedBox(height: 12),
                      if (company.id != null && !company.isPublicProfile)
                        _field(
                          context,
                          copy.isArabic
                              ? 'التراخيص المهنية'
                              : 'Professional licenses',
                          copy.isArabic
                              ? 'لم تُراجع هنا'
                              : 'No license verification recorded here',
                        ),
                      if (company.id != null &&
                          !company.isPublicProfile &&
                          context.read<ClaimRepository?>() != null)
                        OutlinedButton(
                          onPressed: () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => ClaimsScreen(
                                copy: copy,
                                companyId: company.id,
                              ),
                            ),
                          ),
                          child: Text(
                            copy.isArabic
                                ? 'مطالبة بتمثيل الشركة'
                                : 'Claim company representation',
                          ),
                        ),
                      for (final branch in company.branches)
                        _field(
                          context,
                          copy.isArabic ? 'الفرع' : 'Branch',
                          copy.isArabic
                              ? '${branch.nameAr} · ${branch.cityAr}'
                              : '${branch.nameEn} · ${branch.cityEn}',
                        ),
                      if (company.id == null)
                        Text(
                          copy.sectorDemoNote,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                    ],
                  ),
                ),
                ...actions,
                if (!company.isPublicProfile && company.id != null)
                  ?AccountSavedRecords.available(
                    context,
                    copy,
                    item: (
                      kind: SavedKind.follow,
                      id: company.id!,
                      english: company.name,
                      arabic: company.nameAr ?? company.name,
                    ),
                  ),
                if (community != null)
                  WorkspaceLink(
                    label: copy.local('Company reviews', 'تقييمات الشركة'),
                    onTap: () => openWorkspace(
                      context,
                      CompanyReviewsScreen(
                        copy: copy,
                        companyId: company.id!,
                        repository: community,
                        signedIn:
                            context.read<AuthRepository?>()?.profile != null,
                      ),
                    ),
                  ),
                if (community != null)
                  WorkspaceLink(
                    label: copy.local(
                      'Request company contact',
                      'اطلب التواصل مع الشركة',
                    ),
                    onTap: () => openWorkspace(
                      context,
                      DirectoryContactScreen(
                        company: company,
                        copy: copy,
                        repository: community,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(BuildContext context, String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 3),
        Text(value, style: Theme.of(context).textTheme.bodyLarge),
      ],
    ),
  );
}
