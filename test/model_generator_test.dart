import 'package:test/test.dart';
import 'package:vgv_cli/core/utils/model_generator.dart';

void main() {
  final gen = ModelGenerator();

  test('infers primitive types and marks nulls nullable', () {
    final files = gen.build(name: 'User', json: <String, dynamic>{
      'id': 'x',
      'age': 3,
      'score': 1.5,
      'active': true,
      'nickname': null,
    });
    final model = files['lib/models/user_model.dart']!;
    expect(model, contains('required String id,'));
    expect(model, contains('required int age,'));
    expect(model, contains('required double score,'));
    expect(model, contains('required bool active,'));
    expect(model, contains('dynamic nickname,'));
    expect(model, contains('factory UserModel.fromJson'));
  });

  test('nested object becomes a nested class with fromModel wiring', () {
    final files = gen.build(name: 'User', json: <String, dynamic>{
      'address': <String, dynamic>{'street': 'Main', 'zip': '1000'},
    });
    final model = files['lib/models/user_model.dart']!;
    final entity = files['lib/models/user_entity.dart']!;
    expect(model, contains('abstract class AddressModel'));
    expect(model, contains('required AddressModel address,'));
    expect(entity, contains('address: AddressEntity.fromModel(model.address),'));
  });

  test('list of objects becomes List<ElementModel> + .map(fromModel)', () {
    final files = gen.build(name: 'Cart', json: <String, dynamic>{
      'orders': <dynamic>[
        <String, dynamic>{'orderId': 'o1', 'total': 12.5},
      ],
    });
    final model = files['lib/models/cart_model.dart']!;
    final entity = files['lib/models/cart_entity.dart']!;
    // "orders" -> singularized element class "Order".
    expect(model, contains('abstract class OrderModel'));
    expect(model, contains('required List<OrderModel> orders,'));
    expect(entity,
        contains('orders: model.orders.map(OrderEntity.fromModel).toList(),'));
  });

  test('list of primitives stays List<primitive>', () {
    final files = gen.build(name: 'User', json: <String, dynamic>{
      'roles': <dynamic>['admin', 'user'],
    });
    final model = files['lib/models/user_model.dart']!;
    expect(model, contains('required List<String> roles,'));
  });

  test('feature placement puts files under lib/features/<f>/', () {
    final files = gen.build(
      name: 'User',
      feature: 'account',
      json: <String, dynamic>{'id': 'x'},
    );
    expect(files.keys, contains('lib/features/account/data/models/user_model.dart'));
    expect(
        files.keys, contains('lib/features/account/domain/entities/user_entity.dart'));
  });

  test('rejects a non-object top-level JSON', () {
    expect(
      () => gen.build(name: 'X', json: <dynamic>[1, 2, 3]),
      throwsA(isA<FormatException>()),
    );
  });

  String modelOf(Object? json, {String name = 'X'}) =>
      gen.build(name: name, json: json)['lib/models/x_model.dart']!;

  test('keys that are not the field name get a JsonKey', () {
    // Without it `fromJson` looks up `firstName` and crashes on the sample.
    final model = modelOf(<String, dynamic>{'first_name': 'Ann', 'userID': 1, 'ok': true});
    expect(model, contains("@JsonKey(name: 'first_name') required String firstName,"));
    expect(model, contains("@JsonKey(name: 'userID') required int userId,"));
    expect(model, contains('    required bool ok,'));
    expect(model, startsWith('// ignore_for_file: invalid_annotation_target'));
  });

  test('reserved words, digits and repeated names stay valid', () {
    final model = modelOf(<String, dynamic>{
      'class': 'a', '2fa': true, 'user_name': 'a', 'userName': 'b', r'$ref': 'r',
    });
    expect(model, contains("@JsonKey(name: 'class') required String classValue,"));
    expect(model, contains("@JsonKey(name: '2fa') required bool value2fa,"));
    expect(model, contains("@JsonKey(name: 'user_name') required String userName,"));
    expect(model, contains("@JsonKey(name: 'userName') required String userName2,"));
    expect(model, contains(r"@JsonKey(name: '\$ref') required String ref,"));
  });

  test('every element of a list is a sample', () {
    final model = modelOf(<String, dynamic>{
      'items': <dynamic>[
        <String, dynamic>{'price': 10},
        <String, dynamic>{'price': 10.5, 'note': 'n'},
      ],
      'nums': <dynamic>[1, 2.5],
      'tags': <dynamic>['a', null],
      'matrix': <dynamic>[<dynamic>[1], <dynamic>[2, 3]],
      'mixed': <dynamic>[1, 'a'],
    });
    expect(model, contains('required double price,'));
    expect(model, contains('    String? note,'));
    expect(model, contains('required List<double> nums,'));
    expect(model, contains('required List<String?> tags,'));
    expect(model, contains('required List<List<int>> matrix,'));
    expect(model, contains('required List<dynamic> mixed,'));
  });

  test('an empty object is a map: a class cannot have zero fields', () {
    final model = modelOf(<String, dynamic>{'meta': <String, dynamic>{}});
    expect(model, contains('required Map<String, dynamic> meta,'));
    expect(model, isNot(contains('class MetaModel')));
    expect(() => modelOf(<String, dynamic>{}), throwsFormatException);
  });

  test('a root list of objects describes the element', () {
    final model = modelOf(<dynamic>[
      <String, dynamic>{'id': 1, 'name': 'a'},
      <String, dynamic>{'id': 2, 'name': null},
    ]);
    expect(model, contains('required int id,'));
    expect(model, contains('    String? name,'));
  });

  test('nullable nested values convert to entities', () {
    final entity = gen.build(name: 'X', json: <dynamic>[
      <String, dynamic>{
        'geo': <String, dynamic>{'lat': 1},
        'points': <dynamic>[<String, dynamic>{'x': 1}, null],
      },
      <String, dynamic>{'geo': null},
    ])['lib/models/x_entity.dart']!;
    expect(entity, contains('geo: model.geo == null ? null : GeoEntity.fromModel(model.geo!),'));
    expect(entity, contains('points: model.points?.map((PointModel? e) => '
        'e == null ? null : PointEntity.fromModel(e)).toList(),'));
  });

  test('class names: suffix not doubled, digits and collisions handled', () {
    expect(
      gen.build(name: 'UserModel', json: <String, dynamic>{'id': 1}).keys,
      contains('lib/models/user_model.dart'),
    );
    final model = modelOf(<String, dynamic>{
      '3d_model': <String, dynamic>{'a': 1},
      'categories': <dynamic>[<String, dynamic>{'n': 1}],
      'a': <String, dynamic>{'geo': <String, dynamic>{'x': 1}},
      'b': <String, dynamic>{'geo': <String, dynamic>{'y': 1}},
    });
    expect(model, contains('abstract class X3dModelModel '));
    expect(model, contains('abstract class CategoryModel '));
    expect(model, contains('abstract class GeoModel '));
    expect(model, contains('abstract class Geo2Model '));
    expect(() => modelOf(<String, dynamic>{'a': 1}, name: '2fa'), throwsFormatException);
  });
}
