import 'package:cloud_firestore/cloud_firestore.dart';

/// 데이터 위치를 정하는 **유일한** 곳 (2026-12-01 구조 정리).
///
/// 앱 전체 설정(모든 사용자 공용, 읽기 전용)과 사용자 데이터(사용자별 격리)를
/// 여기서 명확히 나눈다. 저장소(repository)·서비스는 경로를 직접 쓰지 말고
/// 반드시 이 클래스를 거친다.
///
/// 나중에 사용자 데이터를 구역별로 나눌 때 — 예: 오래된 링크를 보관함
/// 컬렉션으로 옮기기, 지역별 데이터베이스 분리 — 이 파일만 고치면 된다.
/// (보안 규칙 firestore.rules의 `users/{userId}/{collection}/…`·`config/…`와 짝)

/// 앱 공용 설정 — Firestore `config/…` (클라이언트는 읽기만)
class ConfigPaths {
  ConfigPaths._();
  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  /// 무료 사용 한도 (일·월)
  static DocumentReference<Map<String, dynamic>> get limits =>
      _db.doc('config/limits');

  /// 원격 기능 스위치
  static DocumentReference<Map<String, dynamic>> get features =>
      _db.doc('config/features');

  /// AI 회사·모델
  static DocumentReference<Map<String, dynamic>> get ai => _db.doc('config/ai');
}

/// 한 사용자의 데이터 — Firestore `users/{uid}/…`
class UserPaths {
  final String uid;
  final FirebaseFirestore _db;
  UserPaths(this.uid, {FirebaseFirestore? db})
    : _db = db ?? FirebaseFirestore.instance;

  /// 사용자 문서 (사용량 카운터·요금제 — 서버가 관리하는 필드 포함)
  DocumentReference<Map<String, dynamic>> get root =>
      _db.collection('users').doc(uid);

  /// DB허브 항목 (링크·메모·캡처)
  CollectionReference<Map<String, dynamic>> get links =>
      root.collection('links');

  /// 일정
  CollectionReference<Map<String, dynamic>> get events =>
      root.collection('events');

  /// 마이룸 클립
  CollectionReference<Map<String, dynamic>> get clips =>
      root.collection('video_clips');

  /// 사용자 개인 설정 문서 (예: 'myroom_tags')
  DocumentReference<Map<String, dynamic>> setting(String name) =>
      root.collection('settings').doc(name);
}
