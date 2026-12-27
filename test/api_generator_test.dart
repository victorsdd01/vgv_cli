import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:vgv_cli/core/utils/api_generator.dart';

void main() {
  final gen = ApiGenerator();

  final spec = <String, dynamic>{
    'openapi': '3.0.0',
    'paths': <String, dynamic>{
      '/pets': <String, dynamic>{
        'get': <String, dynamic>{
          'operationId': 'listPets',
          'responses': <String, dynamic>{
            '200': <String, dynamic>{
              'content': <String, dynamic>{
                'application/json': <String, dynamic>{
                  'schema': <String, dynamic>{
                    'type': 'array',
                    'items': <String, dynamic>{r'$ref': '#/components/schemas/Pet'},
                  },
                },
              },
            },
          },
        },
      },
    },
    'components': <String, dynamic>{
      'schemas': <String, dynamic>{
        'Pet': <String, dynamic>{
          'type': 'object',
          'required': <String>['id', 'name'],
          'properties': <String, dynamic>{
            'id': <String, dynamic>{'type': 'integer'},
            'name': <String, dynamic>{'type': 'string'},
            'tag': <String, dynamic>{'type': 'string'},
            'birth_date': <String, dynamic>{'type': 'string', 'format': 'date-time'},
            'owner': <String, dynamic>{r'$ref': '#/components/schemas/Owner'},
          },
        },
        'Owner': <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'id': <String, dynamic>{'type': 'integer'},
          },
        },
      },
    },
  };

  final files = gen.build(name: 'Petstore', spec: spec);
  final models = files['lib/api/petstore/models/petstore_models.dart']!;
  final client = files['lib/api/petstore/datasources/remote/petstore_api.dart']!;

  test('schemas become freezed models with required + nullable fields', () {
    expect(models, contains('abstract class PetModel'));
    expect(models, contains('required int id,'));
    expect(models, contains('required String name,'));
    expect(models, contains('String? tag,'));
  });

  test('date-time maps to DateTime and snake keys get a JsonKey', () {
    expect(models, contains("@JsonKey(name: 'birth_date') DateTime? birthDate,"));
  });

  test('\$ref maps to the referenced model type', () {
    expect(models, contains('OwnerModel? owner,'));
    expect(models, contains('abstract class OwnerModel'));
  });

  test('paths become typed client methods with a resolved return type', () {
    expect(client, contains('class PetstoreApi'));
    expect(client, contains('Future<List<PetModel>> listPets()'));
    expect(client, contains("throw UnimplementedError('TODO: GET /pets')"));
  });

  group('client imports the models file it was generated with', () {
    void expectImportResolves(Map<String, String> generated) {
      final clientPath =
          generated.keys.singleWhere((k) => k.endsWith('_api.dart'));
      final modelsPath =
          generated.keys.singleWhere((k) => k.endsWith('_models.dart'));
      final import = RegExp(r"^import '([^']+)';", multiLine: true)
          .firstMatch(generated[clientPath]!)!
          .group(1)!;
      expect(
        p.url.normalize(p.url.join(p.url.dirname(clientPath), import)),
        modelsPath,
      );
    }

    test('standalone (lib/api/<name>/)', () => expectImportResolves(files));

    test('inside a feature', () => expectImportResolves(
        gen.build(name: 'Petstore', spec: spec, feature: 'pets')));
  });

  group('schemas that are not plain objects', () {
    final files = gen.build(name: 'Shop', spec: <String, dynamic>{
      'paths': <String, dynamic>{},
      'components': <String, dynamic>{
        'schemas': <String, dynamic>{
          'Status': <String, dynamic>{
            'type': 'string',
            'enum': <String>['on', 'sold-out', '2nd', 'class', 'index'],
          },
          'Level': <String, dynamic>{'type': 'integer', 'enum': <int>[-1, 1]},
          'Base': <String, dynamic>{
            'type': 'object',
            'required': <String>['name'],
            'properties': <String, dynamic>{
              'name': <String, dynamic>{'type': 'string'},
              'class': <String, dynamic>{'type': 'string'},
            },
          },
          'Pet': <String, dynamic>{
            'allOf': <dynamic>[
              <String, dynamic>{r'$ref': '#/components/schemas/Base'},
              <String, dynamic>{
                'required': <String>['id', 'nick'],
                'properties': <String, dynamic>{
                  'id': <String, dynamic>{'type': 'integer'},
                  'nick': <String, dynamic>{'type': 'string', 'nullable': true},
                  'status': <String, dynamic>{r'$ref': '#/components/schemas/Status'},
                  'pets': <String, dynamic>{r'$ref': '#/components/schemas/Pets'},
                  'labels': <String, dynamic>{
                    'type': 'object',
                    'additionalProperties': <String, dynamic>{'type': 'integer'},
                  },
                  'gone': <String, dynamic>{r'$ref': '#/components/schemas/Nope'},
                },
              },
            ],
          },
          'Pets': <String, dynamic>{
            'type': 'array',
            'items': <String, dynamic>{r'$ref': '#/components/schemas/Pet'},
          },
          'Empty': <String, dynamic>{'type': 'object'},
          'Loop': <String, dynamic>{r'$ref': '#/components/schemas/Loop'},
        },
      },
    });
    final models = files['lib/api/shop/models/shop_models.dart']!;

    test('an enum becomes a Dart enum with the wire values', () {
      expect(models, contains("@JsonEnum(valueField: 'value')\nenum StatusModel {"));
      expect(models, contains("  soldOut('sold-out'),"));
      expect(models, contains("  value2nd('2nd'),"));
      expect(models, contains("  classValue('class'),"));
      expect(models, contains("  index2('index');")); // every enum has `index`
      expect(models, contains('  minus1(-1),\n  value1(1);'));
    });

    test('allOf merges the fields and the required lists', () {
      final pet = models.substring(models.indexOf('abstract class PetModel'));
      expect(pet, contains('required String name,'));
      expect(pet, contains("@JsonKey(name: 'class') String? classValue,"));
      expect(pet, contains('required int id,'));
      expect(pet, contains(' String? nick,')); // required but nullable
      expect(pet, contains('StatusModel? status,'));
    });

    test('only sends null where the API accepts it', () {
      final pet = models.substring(models.indexOf('abstract class PetModel'));
      expect(pet, contains('  @JsonSerializable(includeIfNull: false)\n  const factory'));
      expect(pet, contains('@JsonKey(includeIfNull: true) String? nick,'));
      expect(pet, contains('    StatusModel? status,'));
      expect(models, startsWith('// ignore_for_file: invalid_annotation_target'));
    });

    test('maps, aliases and unknown references get a type that exists', () {
      expect(models, contains('Map<String, int>? labels,'));
      expect(models, contains('List<PetModel>? pets,'));
      expect(models, contains('dynamic gone,'));
      // A freezed class with no fields does not compile.
      expect(models, isNot(contains('({\n  })')));
      expect(models, isNot(contains('PetsModel')));
      expect(models, isNot(contains('EmptyModel')));
    });

    test('a spec without object schemas has no parts to import', () {
      final onlyEnum = gen.build(name: 'L', spec: <String, dynamic>{
        'components': <String, dynamic>{
          'schemas': <String, dynamic>{
            'Level': <String, dynamic>{'enum': <String>['a']},
          },
        },
      });
      expect(onlyEnum['lib/api/l/models/l_models.dart'], isNot(contains("part '")));
      expect(gen.build(name: 'P', spec: <String, dynamic>{}).keys,
          <String>['lib/api/p/datasources/remote/p_api.dart']);
    });
  });

  group('client', () {
    // As loadYaml returns it: `200:` without quotes is an int key.
    final spec = <dynamic, dynamic>{
      'paths': <dynamic, dynamic>{
        '/pets/{petId}/x{n}': <dynamic, dynamic>{
          'parameters': <dynamic>[
            <dynamic, dynamic>{
              'name': 'petId', 'in': 'path', 'required': true,
              'schema': <dynamic, dynamic>{'type': 'string'},
            },
          ],
          'get': <dynamic, dynamic>{
            'operationId': 'getPet',
            'summary': 'One\nline',
            'parameters': <dynamic>[
              <dynamic, dynamic>{r'$ref': '#/components/parameters/Limit'},
              <dynamic, dynamic>{
                'name': 'since_day', 'in': 'query',
                'schema': <dynamic, dynamic>{'type': 'string', 'format': 'date'},
              },
              <dynamic, dynamic>{
                'name': 'X-Trace', 'in': 'header', 'required': true,
                'schema': <dynamic, dynamic>{'type': 'string'},
              },
            ],
            'responses': <dynamic, dynamic>{
              200: <dynamic, dynamic>{
                'content': <dynamic, dynamic>{
                  'application/json': <dynamic, dynamic>{
                    'schema': <dynamic, dynamic>{r'$ref': '#/components/schemas/Pet'},
                  },
                },
              },
            },
          },
          'delete': <dynamic, dynamic>{
            'responses': <dynamic, dynamic>{
              204: <dynamic, dynamic>{'description': 'gone'},
              'default': <dynamic, dynamic>{
                'content': <dynamic, dynamic>{
                  'application/json': <dynamic, dynamic>{
                    'schema': <dynamic, dynamic>{r'$ref': '#/components/schemas/Pet'},
                  },
                },
              },
            },
          },
        },
        r"/odata/$metadata('x')": <dynamic, dynamic>{
          'post': <dynamic, dynamic>{
            'operationId': 'class',
            'requestBody': <dynamic, dynamic>{
              'required': true,
              'content': <dynamic, dynamic>{
                'application/json': <dynamic, dynamic>{
                  'schema': <dynamic, dynamic>{r'$ref': '#/components/schemas/Pet'},
                },
              },
            },
          },
        },
      },
      'components': <dynamic, dynamic>{
        'parameters': <dynamic, dynamic>{
          'Limit': <dynamic, dynamic>{
            'name': 'limit', 'in': 'query',
            'schema': <dynamic, dynamic>{'type': 'integer'},
          },
        },
        'schemas': <dynamic, dynamic>{
          'Pet': <dynamic, dynamic>{
            'properties': <dynamic, dynamic>{
              'id': <dynamic, dynamic>{'type': 'integer'},
            },
          },
        },
      },
    };
    String client({required bool useHttpClient, String? feature}) => gen
        .build(name: 'Shop', spec: spec, feature: feature, useHttpClient: useHttpClient)
        .entries
        .singleWhere((e) => e.key.endsWith('_api.dart'))
        .value;
    final real = client(useHttpClient: true);

    test('parameters, body and return type come from the spec', () {
      for (final source in <String>[real, client(useHttpClient: false)]) {
        expect(source, contains('Future<PetModel> getPet({required String petId, '
            'required String n, int? limit, DateTime? sinceDay, required String xTrace}) async {'));
        expect(source, contains('Future<void> classValue({required PetModel body}) async {'));
        // `default` describes the errors, not what a 204 returns.
        expect(source, contains(RegExp(r'Future<void> deletePetsPetIdXN\(')));
        expect(source, contains('  /// One line\n'));
      }
    });

    test('calls the HttpClient of the project', () {
      expect(real, contains(r"endpoint: '/pets/${Uri.encodeComponent(petId)}/x${Uri.encodeComponent(n)}',"));
      expect(real, contains('method: RequestType.GET,'));
      expect(real, contains("<String, dynamic>{'limit': limit, "
          "'since_day': sinceDay?.toIso8601String().substring(0, 10)}"
          '..removeWhere((String _, dynamic value) => value == null),'));
      expect(real, contains("headers: <String, dynamic>{'X-Trace': xTrace},"));
      expect(real, contains('return PetModel.fromJson(response.data as Map<String, dynamic>);'));
      expect(real, contains('data: body.toJson(),'));
      expect(real, contains(r"endpoint: '/odata/\$metadata(\'x\')',"));
      expect(real, isNot(contains('UnimplementedError')));
    });

    test('imports the HttpClient from both locations', () {
      expect(real, contains("import '../../../../core/network/http_client.dart';"));
      expect(client(useHttpClient: true, feature: 'pets'),
          contains("import '../../../../../core/network/http_client.dart';"));
    });

    test('does not import models it does not use', () {
      final source = gen.build(name: 'Ping', spec: <String, dynamic>{
        ...ApiSpecs.pet,
        'paths': <String, dynamic>{
          '/ping': <String, dynamic>{'get': <String, dynamic>{}},
        },
      })['lib/api/ping/datasources/remote/ping_api.dart']!;
      expect(source, isNot(contains('import')));
    });
  });
}

/// A minimal spec with one schema.
abstract final class ApiSpecs {
  static const Map<String, dynamic> pet = <String, dynamic>{
    'components': <String, dynamic>{
      'schemas': <String, dynamic>{
        'Pet': <String, dynamic>{
          'properties': <String, dynamic>{
            'id': <String, dynamic>{'type': 'integer'},
          },
        },
      },
    },
  };
}
