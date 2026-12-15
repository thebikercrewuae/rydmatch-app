import 'dart:convert';
import 'package:crypto/crypto.dart';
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
      final googleSignIn = GoogleSignIn(
        scopes: ['email', 'profile'],
      );

      final account = await googleSignIn.signIn();

      if (account == null) return false;

      final authentication = await account.authentication;
      final idToken = authentication.idToken;
      final accessToken = authentication.accessToken;

      if (idToken == null || idToken.isEmpty) {
        debugPrint('Google sign-in: no identity token');
        return false;
      }

      if (accessToken == null || accessToken.isEmpty) {
        debugPrint('Google sign-in: no access token');
        return false;
      }

      final response = await _client.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: accessToken,
      );

      return response.user != null && response.session != null;
    } catch (e) {
      debugPrint('Google sign-in failed: ${e.runtimeType}');
      return false;
    }
  }

  Future<bool> signInWithApple() async {
    try {
      final rawNonce = _client.auth.generateRawNonce();

      final hashedNonce = sha256
          .convert(utf8.encode(rawNonce))
          .toString();

      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: hashedNonce,
      );

      final idToken = credential.identityToken;

      if (idToken == null || idToken.isEmpty) {
        debugPrint('Apple sign-in: no identity token');
        return false;
      }

      final response = await _client.auth.signInWithIdToken(
        provider: OAuthProvider.apple,
        idToken: idToken,
        nonce: rawNonce,
      );

      return response.user != null &&
          response.session != null;
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) {
        debugPrint('Apple sign-in cancelled');
      } else {
        debugPrint('Apple sign-in authorization failed: ${e.code}');
      }

      return false;
    } catch (e) {
      debugPrint('Apple sign-in failed: ${e.runtimeType}');
      return false;
    }
  }
}