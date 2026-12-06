import 'package:flutter/material.dart';

class IndexSearchField extends StatelessWidget {
  const IndexSearchField({
    super.key,
    required this.hint,
    this.compact = false,
    this.controller,
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
    this.onSearch,
  });
  final String hint;
  final bool compact;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onSearch;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: compact ? 48 : 52),
    child: TextField(
      controller: controller,
      focusNode: focusNode,
      textInputAction: TextInputAction.search,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: onSearch == null
            ? const Icon(Icons.search_rounded, size: 20)
            : IconButton(
                onPressed: onSearch,
                tooltip: hint,
                icon: const Icon(Icons.search_rounded, size: 22),
              ),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 13),
      ),
    ),
  );
}
