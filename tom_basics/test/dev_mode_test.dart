import 'package:tom_basics/tom_basics.dart';
import 'package:test/test.dart';

void main() {
  // Development mode and the runtime environment are process-global; every
  // test starts from "nothing set" and leaves it so.
  String? variable;
  final realReader = TomDevMode.environmentReader;
  setUp(() {
    variable = null;
    TomDevMode.enabled = null;
    TomDevMode.environmentReader = () => variable;
    TomRuntime.reset();
  });
  tearDown(() {
    TomDevMode.enabled = null;
    TomDevMode.environmentReader = realReader;
    TomRuntime.reset();
  });

  group('TomDevMode.parse', () {
    test('DEV-1: no variable, or a first part other than TRUE, is off', () {
      for (final value in [
        null,
        '',
        'false',
        'FALSE,a=b',
        '1',
        'yes',
        'truex',
      ]) {
        final parsed = TomDevMode.parse(value);
        expect(parsed.enabled, isFalse, reason: '$value');
        expect(parsed.details, isEmpty, reason: '$value');
      }
    });

    test('DEV-2: TRUE in any case switches it on, alone or with details', () {
      expect(TomDevMode.parse('TRUE').enabled, isTrue);
      expect(TomDevMode.parse('true').enabled, isTrue);
      expect(TomDevMode.parse(' True ,a=b').enabled, isTrue);
    });

    test('DEV-3: details are the key=value parts after the switch', () {
      expect(
        TomDevMode.parse('TRUE,keys=sample, tenant = demo,flag,,x=a=b').details,
        {'keys': 'sample', 'tenant': 'demo', 'flag': '', 'x': 'a=b'},
      );
    });
  });

  group('TomDevMode', () {
    test(
      'DEV-4: off by default; the variable switches it on, with details',
      () {
        expect(TomDevMode.isEnabled, isFalse);
        variable = 'TRUE,keys=sample';
        expect(TomDevMode.isEnabled, isTrue);
        expect(TomDevMode.details, {'keys': 'sample'});
      },
    );

    test('DEV-5: the flag set in code wins over the variable either way', () {
      TomDevMode.enabled = true;
      expect(TomDevMode.isEnabled, isTrue);
      expect(TomDevMode.details, isEmpty);
      variable = 'TRUE';
      TomDevMode.enabled = false;
      expect(TomDevMode.isEnabled, isFalse);
      expect(TomDevMode.details, isEmpty);
    });

    test('DEV-6: development fallbacks are permitted in development mode or '
        'a development or test runtime, and nowhere else', () {
      expect(
        TomDevMode.permitsDevelopmentFallbacks,
        isFalse,
        reason: 'no environment set reads as production',
      );

      TomRuntime.addEnvironment(TomEnvironment('prod'));
      TomRuntime.setCurrentEnvironment('prod');
      expect(TomDevMode.permitsDevelopmentFallbacks, isFalse);
      TomDevMode.enabled = true;
      expect(TomDevMode.permitsDevelopmentFallbacks, isTrue);
      TomDevMode.enabled = null;

      TomRuntime.addEnvironment(TomEnvironment('dev', isDevelopment: true));
      TomRuntime.setCurrentEnvironment('dev');
      expect(TomDevMode.permitsDevelopmentFallbacks, isTrue);

      TomRuntime.addEnvironment(TomEnvironment('test', isTest: true));
      TomRuntime.setCurrentEnvironment('test');
      expect(TomDevMode.permitsDevelopmentFallbacks, isTrue);
    });

    test('DEV-8: a production environment ignores the variable; development '
        'mode set in code and a development or test environment still '
        'permit; no environment reads the variable', () {
      variable = 'TRUE';
      expect(
        TomDevMode.permitsDevelopmentFallbacks,
        isTrue,
        reason: 'no environment set: the variable decides',
      );
      expect(TomDevMode.isVariableIgnored, isFalse);

      // A production environment, whatever its name: neither flag set.
      TomRuntime.addEnvironment(TomEnvironment('customer-live'));
      TomRuntime.setCurrentEnvironment('customer-live');
      expect(TomDevMode.isEnabled, isTrue, reason: 'the mode itself is on');
      expect(
        TomDevMode.permitsDevelopmentFallbacks,
        isFalse,
        reason: 'a production environment wins over the variable',
      );
      expect(TomDevMode.isVariableIgnored, isTrue);

      TomDevMode.enabled = true;
      expect(
        TomDevMode.permitsDevelopmentFallbacks,
        isTrue,
        reason: 'development mode set in code always wins',
      );
      expect(TomDevMode.isVariableIgnored, isFalse);
      TomDevMode.enabled = null;

      TomRuntime.addEnvironment(TomEnvironment('dev', isDevelopment: true));
      TomRuntime.setCurrentEnvironment('dev');
      expect(TomDevMode.permitsDevelopmentFallbacks, isTrue);
      expect(TomDevMode.isVariableIgnored, isFalse);

      // The fallback a server takes when nobody named an environment.
      TomRuntime.addEnvironment(TomEnvironment('prod'));
      TomRuntime.setCurrentEnvironment(null, 'prod');
      expect(TomDevMode.permitsDevelopmentFallbacks, isFalse);
      variable = null;
      expect(TomDevMode.isVariableIgnored, isFalse);
    });

    test('DEV-7: currentEnvironmentOrNull answers without throwing', () {
      expect(TomRuntime.currentEnvironmentOrNull, isNull);
      TomRuntime.addEnvironment(TomEnvironment('dev', isDevelopment: true));
      TomRuntime.setCurrentEnvironment('dev');
      expect(TomRuntime.currentEnvironmentOrNull?.env, 'dev');
    });
  });
}
