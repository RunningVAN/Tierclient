// 临时工具：生成一份真实凭据对应的 TOML，用于手工内核联调（非产品代码）。
import 'dart:io';

import 'package:astral/data/services/log_service.dart';
import 'package:astral/data/tierhub/tierhub_api.dart';
import 'package:astral/data/tierhub/tierhub_endpoints.dart';
import 'package:astral/data/tierhub/tierhub_profile_builder.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('dump toml', () async {
    final api = TierhubApi(LogService());
    final ep =
        TierhubEndpoints.defaults().copyWith(serverBaseUrl: 'http://127.0.0.1:8000');
    final session = await api.login(
      ep,
      username: 'tctest6986',
      password: 'Passw0rd!2026',
    );
    final join = await api.joinParams(ep);
    final cred = await api.issueCredential(
      ep,
      csrfToken: session.csrfToken,
      type: 'node',
      label: 'tierclient-core-probe',
      allowRelay: false,
    );
    final profile = const TierhubProfileBuilder().build(
      endpoints: ep.copyWith(peerUris: join.peerUris),
      credential: cred,
    );
    final dir = Platform.environment['TIERCLIENT_PROBE_DIR'] ??
        r'C:\Users\runni\AppData\Roaming\Tencent\Marvis\User\oAN1i2eP6dL9kfeh2Xha8Py7ceBw\workspace\conv_0c0295b6f3484fa89c3854d2d25f4487\temp';
    File('$dir\\probe.toml').writeAsStringSync(profile.toml);
    File('$dir\\probe_meta.txt').writeAsStringSync(
      'rowId=${cred.rowId}\ncredentialId=${cred.credentialId}\n'
      'network=${profile.networkName}\npeer=${join.peerUris.join(",")}\n'
      'instancePath=${profile.instancePath}\ncsrf=${session.csrfToken}\n',
    );
    // ignore: avoid_print
    print('WROTE $dir\\probe.toml');
  }, timeout: const Timeout(Duration(seconds: 60)));
}
