import 'package:test/test.dart';
import 'package:vgv_cli/core/utils/dart_names.dart';
import 'package:vgv_cli/core/utils/recase.dart';

void main() {
  test('field names are always valid identifiers', () {
    expect(dartFieldName('first_name'), 'firstName');
    expect(dartFieldName('class'), 'classValue');
    expect(dartFieldName('int'), 'intValue'); // would shadow the type
    expect(dartFieldName('hashCode'), 'hashCodeValue');
    expect(dartFieldName('2fa'), 'value2fa');
    expect(dartFieldName('---'), 'field');
    expect(dartFieldName('@type'), 'type');
  });

  test('accents are transliterated instead of splitting the word', () {
    expect(ReCase('sesión').snakeCase, 'sesion');
    expect(ReCase('Año Nuevo').pascalCase, 'AnoNuevo');
    expect(ReCase('sesio\u0301n').snakeCase, 'sesion'); // decomposed
  });

  test('usable names start with a letter', () {
    expect(isUsableName('orderHistory'), isTrue);
    expect(isUsableName('2fa'), isFalse);
    expect(isUsableName('***'), isFalse);
    expect(isUsableName(''), isFalse);
  });

  test('string literals are escaped', () {
    expect(dartString(r"a'b$c\d"), r"'a\'b\$c\\d'");
    expect(dartString('a\nb'), r"'a\nb'");
  });

  test('singularize', () {
    expect(singularize('Orders'), 'Order');
    expect(singularize('Categories'), 'Category');
    expect(singularize('Boxes'), 'Box');
    expect(singularize('OrderMovies'), 'OrderMovie');
    expect(singularize('Status'), isNull);
    expect(singularize('Address'), isNull);
    expect(singularize('Series'), isNull);
    expect(singularize('Data'), isNull);
  });

  test('uniqueName numbers the repeats', () {
    final taken = <String>{};
    expect(
      <String>[for (var i = 0; i < 3; i++) uniqueName('id', taken)],
      <String>['id', 'id2', 'id3'],
    );
  });
}
