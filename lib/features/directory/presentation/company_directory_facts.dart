import 'package:flutter/material.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../domain/company.dart';

class CompanyDirectoryFacts extends StatelessWidget {
  const CompanyDirectoryFacts({
    super.key,
    required this.company,
    required this.copy,
  });

  final Company company;
  final AppCopy copy;

  @override
  Widget build(BuildContext context) {
    final review = company.effectiveReviewedAt;
    final source = company.effectiveDataSource;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LabelValue(
          copy.countryLabel,
          (copy.isArabic
                  ? company.countryAr ?? company.country
                  : company.country) ??
              copy.unavailable,
        ),
        LabelValue(
          copy.businessActivityLabel,
          copy.isArabic
              ? company.businessActivityAr ?? company.businessActivity
              : company.businessActivity,
        ),
        LabelValue(
          copy.local('Verification', 'التحقق'),
          copy.companyTrustLabel(company),
        ),
        LabelValue(
          copy.lastReviewedLabel,
          review == null
              ? copy.unavailable
              : MaterialLocalizations.of(context).formatShortDate(review),
        ),
        LabelValue(
          copy.primaryDataSourceLabel,
          source == null || source.trim().isEmpty ? copy.unavailable : source,
        ),
        LabelValue(
          copy.local('Products', 'المنتجات'),
          company.products.isEmpty
              ? copy.unavailable
              : company.products
                    .map(
                      (product) => copy.local(product.nameEn, product.nameAr),
                    )
                    .join(copy.local(', ', '، ')),
        ),
        ExpansionTile(
          title: Text(
            copy.local('Field sources and review', 'مصادر الحقول والمراجعة'),
          ),
          children: [
            LabelValue(
              copy.local('Public review reference', 'مرجع المراجعة المنشور'),
              company.verificationEvidence?.reference ?? copy.unavailable,
            ),
            for (final product in company.products)
              CompanyProductProvenance(product: product, copy: copy),
            LabelValue(
              copy.local(
                'Independent evidence for the company–product link',
                'الدليل المستقل على ارتباط الشركة بالمنتج',
              ),
              copy.unavailable,
            ),
          ],
        ),
      ],
    );
  }
}

class CompanyProductProvenance extends StatelessWidget {
  const CompanyProductProvenance({
    super.key,
    required this.product,
    required this.copy,
  });

  final CompanyProduct product;
  final AppCopy copy;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      LabelValue(
        copy.local('Product', 'المنتج'),
        copy.local(product.nameEn, product.nameAr),
      ),
      LabelValue(
        copy.local('Published product source', 'مصدر المنتج المنشور'),
        product.source ?? copy.unavailable,
      ),
      LabelValue(
        copy.local('Product review date', 'تاريخ مراجعة المنتج'),
        product.reviewedAt == null
            ? copy.unavailable
            : MaterialLocalizations.of(
                context,
              ).formatShortDate(product.reviewedAt!),
      ),
    ],
  );
}

class DirectorySupplierComparison extends StatefulWidget {
  const DirectorySupplierComparison({
    super.key,
    required this.companies,
    required this.copy,
    required this.openCompany,
  });

  final List<Company> companies;
  final AppCopy copy;
  final void Function(BuildContext, Company) openCompany;

  @override
  State<DirectorySupplierComparison> createState() =>
      _DirectorySupplierComparisonState();
}

class _DirectorySupplierComparisonState
    extends State<DirectorySupplierComparison> {
  final _selected = <String>{};

  @override
  Widget build(BuildContext context) {
    final copy = widget.copy;
    final selections = widget.companies
        .where((company) => _selected.contains(company.id))
        .toList();
    return WorkspacePage(
      title: copy.local('Compare suppliers', 'قارن الموردين'),
      children: [
        Text(
          copy.local(
            'Choose up to three suppliers to compare their published information.',
            'اختر حتى ثلاثة موردين لمقارنة بياناتهم المنشورة.',
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final company in widget.companies)
              FilterChip(
                label: Text(company.localizedName(copy.isArabic)),
                selected: _selected.contains(company.id),
                onSelected:
                    !_selected.contains(company.id) && _selected.length == 3
                    ? null
                    : (selected) => setState(() {
                        if (selected) {
                          _selected.add(company.id!);
                        } else {
                          _selected.remove(company.id);
                        }
                      }),
              ),
          ],
        ),
        if (selections.length >= 2)
          AdaptiveGrid(
            children: [
              for (final company in selections)
                ContentPanel(
                  title: company.localizedName(copy.isArabic),
                  children: [
                    CompanyDirectoryFacts(company: company, copy: copy),
                    WorkspaceLink(
                      label: copy.local(
                        'Open company profile',
                        'افتح ملف الشركة',
                      ),
                      onTap: () => widget.openCompany(context, company),
                    ),
                  ],
                ),
            ],
          ),
      ],
    );
  }
}
