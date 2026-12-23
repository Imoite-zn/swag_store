import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/async_button.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/problem_text.dart';
import 'package:shoe_app/components/product_art.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/money.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/pages/sell_page.dart';
import 'package:shoe_app/theme/app_theme.dart';

class AddProductPage extends StatefulWidget {
  const AddProductPage({super.key});

  static void open(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const AddProductPage()));

  @override
  State<AddProductPage> createState() => _AddProductPageState();
}

class _AddProductPageState extends State<AddProductPage> {
  static const _colors = {
    'Green': Color(0xFF5D9B3A),
    'Orange': Color(0xFFF08A24),
    'Red': Color(0xFFD23B34),
    'Yellow': Color(0xFFE8B013),
    'Purple': Color(0xFF7B6CC9),
    'Blue': Color(0xFF2D86B5),
    'Brown': Color(0xFFB9793A),
  };

  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _unit = TextEditingController();
  final _price = TextEditingController();
  final _description = TextEditingController();
  final _ingredients = TextEditingController();
  Category? _category;
  ProductArt _art = ProductArt.jar;
  Color _color = _colors.values.first;
  final Set<Diet> _diets = {};
  late Currency _currency =
      context.read<Marketplace>().myVendor?.currency ?? Currency.standard;
  String? _problem;

  @override
  void dispose() {
    for (final c in [_name, _unit, _price, _description, _ingredients]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) {
      setState(() => _problem = 'Fix the fields marked above.');
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final problem = await context.read<Marketplace>().submitProduct(
      name: _name.text,
      description: _description.text,
      ingredients: _ingredients.text,
      category: _category!,
      price: _currency.parse(_price.text)!,
      currency: _currency,
      unit: _unit.text,
      art: _art,
      color: _color,
      diets: {..._diets},
    );
    if (!mounted) return;
    if (problem != null) {
      setState(() => _problem = problem);
      return;
    }
    Navigator.of(context).pop();
    messenger
        .showSnackBar(const SnackBar(content: Text('Product sent for review')));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget field(TextEditingController c, String label,
            {String? Function(String?) validator = requiredText,
            String? helper,
            int lines = 1,
            TextInputType? keyboard}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: TextFormField(
            controller: c,
            minLines: lines,
            maxLines: lines,
            keyboardType: keyboard,
            decoration: InputDecoration(
                labelText: label, helperText: helper, errorMaxLines: 3),
            validator: validator,
          ),
        );
    return MarketScaffold(
      slivers: [
        PageSliver.box(
          bottom: 40,
          child: Form(
            key: _form,
            child: NarrowColumn(children: [
              Text('Add product', style: text.headlineMedium),
              const SizedBox(height: 20),
              field(_name, 'Product name'),
              DropdownButtonFormField<Category>(
                value: _category,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [
                  for (final c in Category.values)
                    DropdownMenuItem(value: c, child: Text(c.label)),
                ],
                validator: (c) => c == null ? 'Required' : null,
                onChanged: (c) => setState(() => _category = c),
              ),
              const SizedBox(height: 14),
              field(_unit, 'Size or weight', helper: 'For example, 340 g jar'),
              CurrencyField(
                value: _currency,
                label: 'Currency',
                onChanged: (c) => setState(() => _currency = c),
              ),
              const SizedBox(height: 14),
              field(_price, 'Price in ${_currency.code}',
                  keyboard:
                      const TextInputType.numberWithOptions(decimal: true),
                  validator: (v) => _currency.parse(v ?? '') == null
                      ? 'Enter a price above zero, like 1,250'
                      : null),
              field(_description, 'Description', lines: 3),
              field(_ingredients, 'Full ingredient list',
                  lines: 3, helper: 'Synthetic additives are not accepted.'),
              Text('Suitable for', style: text.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final d in Diet.values)
                    FilterChip(
                      label: Text(d.label),
                      selected: _diets.contains(d),
                      onSelected: (on) =>
                          setState(() => on ? _diets.add(d) : _diets.remove(d)),
                    ),
                ],
              ),
              const SizedBox(height: 22),
              Text('Picture', style: text.titleMedium),
              const SizedBox(height: 10),
              Row(
                children: [
                  Container(
                    width: 130,
                    height: 130,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                        color: _category?.tint ?? AppColors.sprout,
                        borderRadius: BorderRadius.circular(16)),
                    child: ProductArtView(art: _art, color: _color),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      spacing: 12,
                      children: [
                        DropdownButtonFormField<ProductArt>(
                          value: _art,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Shape'),
                          items: [
                            for (final a in ProductArt.values)
                              DropdownMenuItem(value: a, child: Text(a.label)),
                          ],
                          onChanged: (a) => setState(() => _art = a!),
                        ),
                        DropdownButtonFormField<Color>(
                          value: _color,
                          isExpanded: true,
                          decoration:
                              const InputDecoration(labelText: 'Colour'),
                          items: [
                            for (final e in _colors.entries)
                              DropdownMenuItem(
                                  value: e.value, child: Text(e.key)),
                          ],
                          onChanged: (c) => setState(() => _color = c!),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (_problem != null) ProblemText(_problem!),
              const SizedBox(height: 22),
              AsyncButton(onPressed: _submit, label: 'Send for review'),
            ]),
          ),
        ),
      ],
    );
  }
}
