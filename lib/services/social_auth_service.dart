import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SocialAuthService {
  static final SocialAuthService _instance = SocialAuthService._internal();
  factory SocialAuthService() => _instance;
  SocialAuthService._internal();

  SupabaseClient get _client => Supabase.instance.client;

  Future<bool> signInWithGoogle() async {
    try {
      final googleSignIn = GoogleSignIn(scopes: ['email', 'profile']);
      final account = await googleSignIn.signIn();

      if (account == null) return false;

      final headers = await account.authHeaders;
      final token = headers['Authorization']?.replaceAll('Bearer ', '');

      if (token == null || token.isEmpty) {
        debugPrint('Google sign-in: no auth token');
        return false;
      }

      final response = await _client.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: token,
      );

      return response.user != null;
    } catch (e) {
      debugPrint('Google sign-in error: $e');
      return false;
    }
  }

  Future<bool> signInWithApple() async {
    try {
      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
      );

      final idToken = credential.identityToken;
      if (idToken == null) {
        debugPrint('Apple sign-in: no identity token');
        return false;
      }

      final response = await _client.auth.signInWithIdToken(
        provider: OAuthProvider.apple,
        idToken: idToken,
      );

      return response.user != null;
    } on SignInWithAppleAuthorizationException catch (e) {
      debugPrint('Apple sign-in cancelled: $e');
      return false;
    } catch (e) {
      debugPrint('Apple sign-in error: $e');
      return false;
    }
  }
}