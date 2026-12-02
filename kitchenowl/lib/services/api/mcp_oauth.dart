import 'dart:convert';

import 'package:kitchenowl/services/api/api_service.dart';

class McpOAuthRequestInfo {
  final String clientId;
  final String clientName;
  final String redirectUri;
  final String scope;
  final String? state;
  final String? resource;

  const McpOAuthRequestInfo({
    required this.clientId,
    required this.clientName,
    required this.redirectUri,
    required this.scope,
    this.state,
    this.resource,
  });

  factory McpOAuthRequestInfo.fromJson(Map<String, dynamic> json) {
    return McpOAuthRequestInfo(
      clientId: json['client_id'] as String,
      clientName: json['client_name'] as String,
      redirectUri: json['redirect_uri'] as String,
      scope: json['scope'] as String,
      state: json['state'] as String?,
      resource: json['resource'] as String?,
    );
  }
}

extension McpOAuthApi on ApiService {
  static const baseRoute = '/mcp/oauth';

  Future<McpOAuthRequestInfo?> getMcpOAuthRequest(
    Map<String, String> queryParams,
  ) async {
    if (!isAuthenticated()) return null;
    final res = await get(
      '$baseRoute/authorize',
      queryParameters: queryParams,
    );
    if (res.statusCode == 200) {
      final body = jsonDecode(res.body) as Map<String, dynamic>;

      return McpOAuthRequestInfo.fromJson(body);
    }

    return null;
  }

  Future<String?> submitMcpOAuthDecision({
    required Map<String, String> queryParams,
    required bool approve,
  }) async {
    if (!isAuthenticated()) return null;
    final res = await post(
      '$baseRoute/authorize',
      jsonEncode(<String, dynamic>{
        ...queryParams,
        'approve': approve,
      }),
      extraHeaders: const {'Content-Type': 'application/json'},
    );
    if (res.statusCode == 200) {
      final body = jsonDecode(res.body) as Map<String, dynamic>;

      return body['redirect_uri'] as String?;
    }

    return null;
  }
}
