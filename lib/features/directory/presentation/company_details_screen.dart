import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../claims/domain/claim_repository.dart';
import '../../claims/presentation/claims_screen.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/theme/app_tokens.dart';
import '../domain/company.dart';

class CompanyDetailsScreen extends StatelessWidget {
  const CompanyDetailsScreen({
    super.key,
    required this.company,
    required this.copy,
  });

  final Company company;
  final AppCopy copy;

  @override
  Widget build(BuildContext context) {
    final reviewedAt = company.effectiveReviewedAt;
    final source = company.effectiveDataSource;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          company.localizedName(copy.isArabic),
          textDirection: company.nameAr == null ? TextDirection.ltr : null,
          textAlign: TextAlign.end,
        ),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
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
                        company.localizedName(copy.isArabic),
                        textDirection: company.nameAr == null
                            ? TextDirection.ltr
                            : null,
                        textAlign: TextAlign.end,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 8),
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
                      if (company.isVerified)
                        _field(
                          context,
                          copy.isArabic
                              ? 'مرجع التحقق المنشور'
                              : 'Public verification reference',
                          company.verificationEvidence!.reference,
                        ),
                      const SizedBox(height: 12),
                      if (company.id != null)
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
