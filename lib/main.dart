import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:excel/excel.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
void main() => runApp(const MyApp());
class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext c) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Auto Data Entry',
    theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
    home: const HomePage());
}
class DB {
  static Database? _db;
  static Future<Database> get db async {
    if (_db != null) return _db!;
    final dir = await getDatabasesPath();
    _db = await openDatabase(p.join(dir, 'auto.db'), version: 1,
      onCreate: (d, v) async {
        await d.execute('CREATE TABLE forms(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT)');
        await d.execute('CREATE TABLE fields(id INTEGER PRIMARY KEY AUTOINCREMENT, form_id INTEGER, name TEXT, type TEXT)');
        await d.execute('CREATE TABLE entries(id INTEGER PRIMARY KEY AUTOINCREMENT, form_id INTEGER, data TEXT, created TEXT)');
      });
    return _db!;
  }
}
class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}
class _HomePageState extends State<HomePage> {
  List<Map<String, Object?>> forms = [];
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    final d = await DB.db;
    forms = await d.query('forms', orderBy: 'id DESC');
    if (mounted) setState(() {});
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Auto Data Entry')),
    body: forms.isEmpty
      ? const Center(child: Text('No form yet.\nTap New Form to create.', textAlign: TextAlign.center))
      : ListView.builder(itemCount: forms.length, itemBuilder: (c, i) {
          final f = forms[i];
          return Card(child: ListTile(
            leading: const Icon(Icons.description),
            title: Text('${f['name']}'),
            trailing: IconButton(icon: const Icon(Icons.delete, color: Colors.red),
              onPressed: () async {
                final d = await DB.db;
                await d.delete('entries', where: 'form_id=?', whereArgs: [f['id']]);
                await d.delete('fields', where: 'form_id=?', whereArgs: [f['id']]);
                await d.delete('forms', where: 'id=?', whereArgs: [f['id']]);
                load();
              }),
            onTap: () async {
              await Navigator.push(context, MaterialPageRoute(
                builder: (_) => EntriesPage(formId: f['id'] as int, formName: '${f['name']}')));
              load();
            }));
        }),
    floatingActionButton: FloatingActionButton.extended(
      icon: const Icon(Icons.add), label: const Text('New Form'),
      onPressed: () async {
        await Navigator.push(context, MaterialPageRoute(builder: (_) => const CreateFormPage()));
        load();
      }));
}
class CreateFormPage extends StatefulWidget {
  const CreateFormPage({super.key});
  @override
  State<CreateFormPage> createState() => _CreateFormPageState();
}
class _CreateFormPageState extends State<CreateFormPage> {
  final nameC = TextEditingController();
  final fieldCs = <TextEditingController>[TextEditingController()];
  final types = <String>['Text'];
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Create Form')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      TextField(controller: nameC, decoration: const InputDecoration(
        labelText: 'Form name (e.g. Customer)', border: OutlineInputBorder())),
      const SizedBox(height: 20),
      const Text('Fields', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      for (int i = 0; i < fieldCs.length; i++)
        Padding(padding: const EdgeInsets.only(top: 12), child: Row(children: [
          Expanded(child: TextField(controller: fieldCs[i], decoration: InputDecoration(
            labelText: 'Field ${i + 1} (e.g. Name)', border: const OutlineInputBorder()))),
          const SizedBox(width: 8),
          DropdownButton<String>(value: types[i],
            items: ['Text', 'Number', 'Date'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
            onChanged: (v) => setState(() => types[i] = v!)),
          IconButton(icon: const Icon(Icons.close), onPressed: () {
            if (fieldCs.length > 1) setState(() { fieldCs.removeAt(i); types.removeAt(i); });
          }),
        ])),
      TextButton.icon(icon: const Icon(Icons.add), label: const Text('Add Field'),
        onPressed: () => setState(() { fieldCs.add(TextEditingController()); types.add('Text'); })),
      const SizedBox(height: 20),
      FilledButton(onPressed: () async {
        final fields = fieldCs.map((e) => e.text.trim()).where((e) => e.isNotEmpty).toList();
        if (nameC.text.trim().isEmpty || fields.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Form name and at least 1 field needed')));
          return;
        }
        final d = await DB.db;
        final id = await d.insert('forms', {'name': nameC.text.trim()});
        for (int i = 0; i < fieldCs.length; i++) {
          if (fieldCs[i].text.trim().isEmpty) continue;
          await d.insert('fields', {'form_id': id, 'name': fieldCs[i].text.trim(), 'type': types[i]});
        }
        if (mounted) Navigator.pop(context);
      }, child: const Text('Save Form')),
    ]));
}
class EntriesPage extends StatefulWidget {
  final int formId; final String formName;
  const EntriesPage({super.key, required this.formId, required this.formName});
  @override
  State<EntriesPage> createState() => _EntriesPageState();
}
class _EntriesPageState extends State<EntriesPage> {
  List<Map<String, Object?>> fields = [];
  List<Map<String, Object?>> entries = [];
  String search = '';
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    final d = await DB.db;
    fields = await d.query('fields', where: 'form_id=?', whereArgs: [widget.formId], orderBy: 'id');
    entries = await d.query('entries', where: 'form_id=?', whereArgs: [widget.formId], orderBy: 'id DESC');
    if (mounted) setState(() {});
  }
  Future<void> exportExcel() async {
    final excel = Excel.createExcel();
    final sheet = excel[widget.formName];
    sheet.appendRow(fields.map((f) => TextCellValue('${f['name']}')).toList());
    for (final e in entries) {
      final data = jsonDecode('${e['data']}') as Map<String, dynamic>;
      sheet.appendRow(fields.map((f) => TextCellValue('${data[f['name']] ?? ''}')).toList());
    }
    final bytes = excel.encode();
    if (bytes == null) return;
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, '${widget.formName}.xlsx'));
    await file.writeAsBytes(bytes);
    await Share.shareXFiles([XFile(file.path)], text: widget.formName);
  }
  @override
  Widget build(BuildContext context) {
    final shown = entries.where((e) =>
      '${e['data']}'.toLowerCase().contains(search.toLowerCase())).toList();
    return Scaffold(
      appBar: AppBar(title: Text(widget.formName), actions: [
        IconButton(icon: const Icon(Icons.table_view),
          tooltip: 'Export Excel', onPressed: exportExcel),
      ]),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: TextField(
          decoration: const InputDecoration(labelText: 'Search',
            prefixIcon: Icon(Icons.search), border: OutlineInputBorder()),
          onChanged: (v) => setState(() => search = v))),
        Expanded(child: shown.isEmpty
          ? const Center(child: Text('No data yet. Tap Add Data.'))
          : ListView.builder(itemCount: shown.length, itemBuilder: (c, i) {
              final e = shown[i];
              final data = jsonDecode('${e['data']}') as Map<String, dynamic>;
              return Card(child: ListTile(
                title: Text(fields.isEmpty ? '' : '${data[fields.first['name']] ?? ''}'),
                subtitle: Text(fields.skip(1)
                  .map((f) => '${f['name']}: ${data[f['name']] ?? ''}').join('\n')),
                trailing: IconButton(icon: const Icon(Icons.delete, color: Colors.red),
                  onPressed: () async {
                    final d = await DB.db;
                    await d.delete('entries', where: 'id=?', whereArgs: [e['id']]);
                    load();
                  }),
                onTap: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) =>
                    EntryFormPage(formId: widget.formId, fields: fields, entry: e)));
                  load();
                }));
            })),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add), label: const Text('Add Data'),
        onPressed: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) =>
            EntryFormPage(formId: widget.formId, fields: fields)));
          load();
        }));
  }
}
class EntryFormPage extends StatefulWidget {
  final int formId;
  final List<Map<String, Object?>> fields;
  final Map<String, Object?>? entry;
  const EntryFormPage({super.key, required this.formId, required this.fields, this.entry});
  @override
  State<EntryFormPage> createState() => _EntryFormPageState();
}
class _EntryFormPageState extends State<EntryFormPage> {
  final cs = <String, TextEditingController>{};
  @override
  void initState() {
    super.initState();
    final old = widget.entry == null ? <String, dynamic>{}
      : jsonDecode('${widget.entry!['data']}') as Map<String, dynamic>;
    for (final f in widget.fields) {
      cs['${f['name']}'] = TextEditingController(text: '${old[f['name']] ?? ''}');
    }
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.entry == null ? 'Add Data' : 'Edit Data')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      for (final f in widget.fields)
        Padding(padding: const EdgeInsets.only(bottom: 12), child: TextField(
          controller: cs['${f['name']}'],
          keyboardType: f['type'] == 'Number' ? TextInputType.number : TextInputType.text,
          readOnly: f['type'] == 'Date',
          onTap: f['type'] == 'Date' ? () async {
            final d = await showDatePicker(context: context,
              initialDate: DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime(2100));
            if (d != null) cs['${f['name']}']!.text =
              '${d.day}/${d.month}/${d.year}';
          } : null,
          decoration: InputDecoration(labelText: '${f['name']}',
            border: const OutlineInputBorder()))),
      FilledButton(onPressed: () async {
        final data = cs.map((k, v) => MapEntry(k, v.text.trim()));
        final d = await DB.db;
        if (widget.entry == null) {
          await d.insert('entries', {'form_id': widget.formId,
            'data': jsonEncode(data), 'created': DateTime.now().toIso8601String()});
        } else {
          await d.update('entries', {'data': jsonEncode(data)},
            where: 'id=?', whereArgs: [widget.entry!['id']]);
        }
        if (mounted) Navigator.pop(context);
      }, child: const Text('Save')),
    ]));
}
