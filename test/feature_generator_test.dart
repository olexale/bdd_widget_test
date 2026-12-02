import 'package:bdd_widget_test/bdd_widget_test.dart';
import 'package:bdd_widget_test/src/generator_options.dart';
import 'package:bdd_widget_test/src/util/fs.dart';
import 'package:bdd_widget_test/src/util/isolate_helper.dart';
import 'package:build/build.dart';
import 'package:build_test/build_test.dart';
import 'package:file/memory.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'util/testing_data.dart';

void main() {
  setUp(() {
    resolvePackageUriFactory = (uri) {
      if (uri.path == 'non-existing-file') {
        return Future.value();
      }
      return Future.syncValue(uri);
    };
    fsInstance = MemoryFileSystem.test();
  });

  test('no customization', () async {
    const expected =
        '// GENERATED CODE - DO NOT MODIFY BY HAND\n'
        '// ignore_for_file: type=lint, type=warning\n'
        '\n'
        "import 'package:material_ui/material_ui.dart';\n"
        "import 'package:flutter_test/flutter_test.dart';\n"
        '\n'
        "import './step/the_app_is_running.dart';\n"
        '\n'
        'void main() {\n'
        "  group('''Testing feature''', () {\n"
        "    testWidgets('''Testing scenario''', (tester) async {\n"
        '      await theAppIsRunning(tester);\n'
        '    });\n'
        '  });\n'
        '}\n';
    const scenario = 'simple';
    await generate(scenario, expected);
  });

  test('existing step should not regenerate', () async {
    const scenario = 'existing_step';
    final dummyStepPath = p.join(
      getStepFolderName(scenario),
      'the_app_is_running.dart',
    );
    const expectedFileContent = '// existing step';
    fs.file(dummyStepPath)
      ..createSync(recursive: true)
      ..writeAsStringSync(expectedFileContent);

    await generate(scenario, null);

    final content = fs.file(dummyStepPath).readAsStringSync();
    expect(content, expectedFileContent);
  });

  test('existing step outside test folder should be found', () async {
    const bddOptions = '''
stepFolderName: my_steps
relativeToTestFolder: false
''';
    fs.file('bdd_options.yaml')
      ..createSync()
      ..writeAsStringSync(bddOptions);

    const scenario = 'existing_step_outside_test_folder';
    final dummyStepPath = p.join(
      fs.currentDirectory.path,
      'my_steps',
      'the_app_is_running.dart',
    );
    fs.file(dummyStepPath)
      ..createSync(recursive: true)
      ..writeAsStringSync('dummy');

    // Builder uses the virtual path 'test/builder_scenarios/$scenario' as featureDir
    const featureDir =
        'test/builder_scenarios/existing_step_outside_test_folder';
    final stepRelPath = p.relative(dummyStepPath, from: featureDir);
    final expectedImportPath = p.join(
      '.',
      p.dirname(stepRelPath),
      'the_app_is_running.dart',
    );

    // note: the import is so weird because p.relative() can not
    // find intersection between two paths (however, somehow it works)
    // not a problem in the real world
    final expected =
        '// GENERATED CODE - DO NOT MODIFY BY HAND\n'
        '// ignore_for_file: type=lint, type=warning\n'
        '\n'
        "import 'package:material_ui/material_ui.dart';\n"
        "import 'package:flutter_test/flutter_test.dart';\n"
        '\n'
        "import '$expectedImportPath';\n"
        '\n'
        'void main() {\n'
        "  group('''Testing feature''', () {\n"
        "    testWidgets('''Testing scenario''', (tester) async {\n"
        '      await theAppIsRunning(tester);\n'
        '    });\n'
        '  });\n'
        '}\n';

    await generate(scenario, expected);
  });

  test('custom bdd_options', () async {
    const bddOptions = '''
stepFolderName: ./scenarios
testMethodName: customName
addHooks: true
hookFolderName: hooksFolder
customHeaders:
  - "import 'package:flutter_test/flutter_test.dart';"
  - "import 'package:my_project/test_helpers.dart';"
''';
    fs.file('bdd_options.yaml')
      ..createSync()
      ..writeAsStringSync(bddOptions);

    const expected =
        '// GENERATED CODE - DO NOT MODIFY BY HAND\n'
        '// ignore_for_file: type=lint, type=warning\n'
        '\n'
        "import 'package:flutter_test/flutter_test.dart';\n"
        "import 'package:my_project/test_helpers.dart';\n"
        '\n'
        "import '../../hooksFolder/hooks.dart';\n"
        "import './scenarios/the_app_is_running.dart';\n"
        '\n'
        'void main() {\n'
        '  setUpAll(() async {\n'
        '    await Hooks.beforeAll();\n'
        '  });\n'
        '  tearDownAll(() async {\n'
        '    await Hooks.afterAll();\n'
        '  });\n'
        '\n'
        "  group('''Testing feature''', () {\n"
        '    Future<void> beforeEach(String title, [List<String>? tags]) async {\n'
        '      await Hooks.beforeEach(title, tags);\n'
        '    }\n'
        '\n'
        '    Future<void> afterEach(String title, bool success,\n'
        '        [List<String>? tags]) async {\n'
        '      await Hooks.afterEach(title, success, tags);\n'
        '    }\n'
        '\n'
        "    customName('''Testing scenario''', (tester) async {\n"
        '      var success = true;\n'
        '      try {\n'
        "        await beforeEach('''Testing scenario''');\n"
        '        await theAppIsRunning(tester);\n'
        '      } catch (_) {\n'
        '        success = false;\n'
        '        rethrow;\n'
        '      } finally {\n'
        '        await afterEach(\n'
        "          '''Testing scenario''',\n"
        '          success,\n'
        '        );\n'
        '      }\n'
        '    });\n'
        '  });\n'
        '}\n';

    const scenario = 'options';
    await generate(scenario, expected);
  });

  test('non-valid include', () async {
    const bddOptions = 'include: non-existing-file';
    fs.file('bdd_options.yaml')
      ..createSync()
      ..writeAsStringSync(bddOptions);

    const scenario = 'options';
    expect(
      () => generate(scenario, ''),
      throwsException,
    );
  });

  test('merge options', () async {
    const includeYaml = 'bdd_options.yaml';
    const externalYaml = 'external_options.yaml';

    fs.file(includeYaml)
      ..createSync()
      ..writeAsStringSync('''
include: $externalYaml
testMethodName: customName
''');

    fs.file(externalYaml)
      ..createSync()
      ..writeAsStringSync('''
stepFolderName: ./scenarios
''');

    const expected =
        '// GENERATED CODE - DO NOT MODIFY BY HAND\n'
        '// ignore_for_file: type=lint, type=warning\n'
        '\n'
        "import 'package:material_ui/material_ui.dart';\n"
        "import 'package:flutter_test/flutter_test.dart';\n"
        '\n'
        "import './scenarios/the_app_is_running.dart';\n"
        '\n'
        'void main() {\n'
        "  group('''Testing feature''', () {\n"
        "    customName('''Testing scenario''', (tester) async {\n"
        '      await theAppIsRunning(tester);\n'
        '    });\n'
        '  });\n'
        '}\n';

    const scenario = 'options';
    await generate(scenario, expected);
  });

  test('nested includes', () async {
    const includeYaml = 'bdd_options.yaml';
    const externalYaml1 = 'external_options_1.yaml';
    const externalYaml2 = 'external_options_2.yaml';
    const externalYaml3 = 'external_options_3.yaml';

    fs.file(includeYaml)
      ..createSync()
      ..writeAsStringSync('''
include: 
  - $externalYaml1
  - $externalYaml2
''');

    fs.file(externalYaml1)
      ..createSync()
      ..writeAsStringSync('''
testMethodName: customName
hookFolderName: hooksFolder
''');

    fs.file(externalYaml2)
      ..createSync()
      ..writeAsStringSync('''
include: $externalYaml3
''');

    fs.file(externalYaml3)
      ..createSync()
      ..writeAsStringSync('''
stepFolderName: ./scenarios
''');

    const expected =
        '// GENERATED CODE - DO NOT MODIFY BY HAND\n'
        '// ignore_for_file: type=lint, type=warning\n'
        '\n'
        "import 'package:material_ui/material_ui.dart';\n"
        "import 'package:flutter_test/flutter_test.dart';\n"
        '\n'
        "import './scenarios/the_app_is_running.dart';\n"
        '\n'
        'void main() {\n'
        "  group('''Testing feature''', () {\n"
        "    customName('''Testing scenario''', (tester) async {\n"
        '      await theAppIsRunning(tester);\n'
        '    });\n'
        '  });\n'
        '}\n';

    const scenario = 'options';
    await generate(
      scenario,
      expected,
      const BuilderOptions(<String, dynamic>{
        'include': externalYaml3,
      }),
    );
  });

  test('Integration test with integration_test dependency', () async {
    fs.file('pubspec.yaml')
      ..createSync()
      ..writeAsStringSync('''
dev_dependencies:
  integration_test:
    sdk: flutter
''');

    const expected =
        '// GENERATED CODE - DO NOT MODIFY BY HAND\n'
        '// ignore_for_file: type=lint, type=warning\n'
        '\n'
        "import 'package:material_ui/material_ui.dart';\n"
        "import 'package:flutter_test/flutter_test.dart';\n"
        "import 'package:integration_test/integration_test.dart';\n"
        '\n'
        "import './step/the_app_is_running.dart';\n"
        '\n'
        'void main() {\n'
        '  IntegrationTestWidgetsFlutterBinding.ensureInitialized();\n'
        '\n'
        "  group('''Testing feature''', () {\n"
        "    testWidgets('''Testing scenario''', (tester) async {\n"
        '      await theAppIsRunning(tester);\n'
        '    });\n'
        '  });\n'
        '}\n';

    const scenario = 'integration';
    await generate(scenario, expected, null, 'integration_test');
  });

  group('includeIntegrationTestBinding: false skips the binding', () {
    const scenario = 'integration';
    const expected =
        '// GENERATED CODE - DO NOT MODIFY BY HAND\n'
        '// ignore_for_file: type=lint, type=warning\n'
        '\n'
        "import 'package:material_ui/material_ui.dart';\n"
        "import 'package:flutter_test/flutter_test.dart';\n"
        "import 'package:integration_test/integration_test.dart';\n"
        '\n'
        "import './step/the_app_is_running.dart';\n"
        '\n'
        'void main() {\n'
        "  group('''Testing feature''', () {\n"
        "    testWidgets('''Testing scenario''', (tester) async {\n"
        '      await theAppIsRunning(tester);\n'
        '    });\n'
        '  });\n'
        '}\n';

    setUp(() {
      fs.file('pubspec.yaml')
        ..createSync()
        ..writeAsStringSync('''
dev_dependencies:
  integration_test:
    sdk: flutter
''');
    });

    test('when set in bdd_options.yaml', () async {
      fs.file('bdd_options.yaml')
        ..createSync()
        ..writeAsStringSync('includeIntegrationTestBinding: false');

      await generate(scenario, expected, null, 'integration_test');
    });

    test('when set in a file included by bdd_options.yaml', () async {
      fs.file('bdd_options.yaml')
        ..createSync()
        ..writeAsStringSync('include: external_options.yaml');
      fs.file('external_options.yaml')
        ..createSync()
        ..writeAsStringSync('includeIntegrationTestBinding: false');

      await generate(scenario, expected, null, 'integration_test');
    });

    test('when set in build.yaml while bdd_options.yaml exists', () async {
      fs.file('bdd_options.yaml')
        ..createSync()
        ..writeAsStringSync('addHooks: false');

      await generate(
        scenario,
        expected,
        const BuilderOptions(<String, dynamic>{
          'includeIntegrationTestBinding': false,
        }),
        'integration_test',
      );
    });
  });

  test('Integration test without integration_test dependency', () async {
    fs.file('pubspec.yaml')
      ..createSync()
      ..writeAsStringSync('''
dev_dependencies:
''');

    const expected =
        '// GENERATED CODE - DO NOT MODIFY BY HAND\n'
        '// ignore_for_file: type=lint, type=warning\n'
        '\n'
        "import 'package:material_ui/material_ui.dart';\n"
        "import 'package:flutter_test/flutter_test.dart';\n"
        '\n'
        "import './step/the_app_is_running.dart';\n"
        '\n'
        'void main() {\n'
        "  group('''Testing feature''', () {\n"
        "    testWidgets('''Testing scenario''', (tester) async {\n"
        '      await theAppIsRunning(tester);\n'
        '    });\n'
        '  });\n'
        '}\n';

    const scenario = 'integration';
    await generate(scenario, expected, null, 'integration_test');
  });

  test('A parse error names the feature file, not the folder', () async {
    const broken = '''
Feature: Testing feature
  Scenario: Testing scenario
    Given the app is running

This line belongs nowhere
''';
    const path = 'test/builder_scenarios/parse_error';
    final logs = <String>[];

    await testBuilder(
      featureBuilder(BuilderOptions.empty),
      {'$pkgName|$path/sample.feature': broken},
      rootPackage: pkgName,
      onLog: (log) => logs.add(log.message),
    );

    // The build reports through the log rather than by throwing, and build_runner
    // prefixes every record with the input it was working on. Matching the
    // parser's own `Failed to parse <path>:` prefix is what separates the file
    // the error came from from the file merely being built.
    expect(
      logs.join(),
      contains('Failed to parse $path/sample.feature:'),
    );
  });

  group('merge', () {
    const defaults = GeneratorOptions();

    test('keeps the defaults when neither side changes them', () {
      final merged = merge(defaults, defaults);
      expect(merged.addHooks, isFalse);
      expect(merged.relativeToTestFolder, isTrue);
      expect(merged.includeIntegrationTestBinding, isTrue);
      expect(merged.literalParameters, isFalse);
    });

    test('a non-default boolean from either side wins', () {
      const changed = GeneratorOptions(
        addHooks: true,
        relativeToTestFolder: false,
        includeIntegrationTestBinding: false,
        literalParameters: true,
      );
      for (final (a, b) in [(changed, defaults), (defaults, changed)]) {
        final merged = merge(a, b);
        expect(merged.addHooks, isTrue);
        expect(merged.relativeToTestFolder, isFalse);
        expect(merged.includeIntegrationTestBinding, isFalse);
        expect(merged.literalParameters, isTrue);
      }
    });
  });

  test('literalParameters from bdd_options.yaml', () async {
    fs.file('bdd_options.yaml')
      ..createSync()
      ..writeAsStringSync('literalParameters: true');

    const featureFile = '''
Feature: Testing feature
  Scenario: Testing scenario
    Then I see "Hello" text
''';

    const expected =
        '// GENERATED CODE - DO NOT MODIFY BY HAND\n'
        '// ignore_for_file: type=lint, type=warning\n'
        '\n'
        "import 'package:material_ui/material_ui.dart';\n"
        "import 'package:flutter_test/flutter_test.dart';\n"
        '\n'
        "import './step/i_see_text.dart';\n"
        '\n'
        'void main() {\n'
        "  group('''Testing feature''', () {\n"
        "    testWidgets('''Testing scenario''', (tester) async {\n"
        "      await iSeeText(tester, 'Hello');\n"
        '    });\n'
        '  });\n'
        '}\n';

    const path = 'test/builder_scenarios/literals';
    await testBuilder(
      featureBuilder(BuilderOptions.empty),
      {'$pkgName|$path/sample.feature': featureFile},
      rootPackage: pkgName,
      outputs: {'$pkgName|$path/sample_test.dart': decodedMatches(expected)},
    );
  });
}

// ----------------------------------------------------------------------------
const pkgName = 'pkg';

Future<void> generate(
  String scenario,
  String? expectedOutput, [
  BuilderOptions? options,
  String testFolderName = 'test',
]) async {
  final path = '$testFolderName/builder_scenarios/$scenario';

  final srcs = <String, String>{
    '$pkgName|$path/sample.feature': minimalFeatureFile,
  };

  await testBuilder(
    featureBuilder(options ?? BuilderOptions.empty),
    srcs,
    rootPackage: pkgName,
    outputs: expectedOutput != null
        ? {
            '$pkgName|$path/sample_test.dart': decodedMatches(expectedOutput),
          }
        : null,
  );
}

String getStepFolderName(String scenario) => p.joinAll([
  fs.currentDirectory.path,
  'test',
  'builder_scenarios',
  scenario,
  'step',
]);
