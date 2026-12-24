import 'package:flutter_test/flutter_test.dart';
import 'package:my_nexus/shared/services/link_metadata_service.dart';

void main() {
  test('플랫폼 도메인은 정확히 분류', () {
    expect(detectLinkCategory('https://youtube.com/shorts/abc'), 'youtube');
    expect(detectLinkCategory('https://m.youtube.com/watch?v=x'), 'youtube');
    expect(detectLinkCategory('https://youtu.be/abc'), 'youtube');
    expect(detectLinkCategory('https://www.instagram.com/reel/x'), 'instagram');
    expect(detectLinkCategory('https://www.threads.com/@a/post/x'), 'threads');
    expect(detectLinkCategory('https://vt.tiktok.com/ZS1/'), 'tiktok');
    expect(detectLinkCategory('https://fb.watch/abc'), 'facebook');
    expect(detectLinkCategory('https://x.com/a/status/1'), 'twitter');
    expect(detectLinkCategory('https://t.co/abc'), 'twitter');
    expect(detectLinkCategory('https://m.blog.naver.com/a/1'), 'naver');
    expect(detectLinkCategory('https://github.com/a/b'), 'github');
    expect(detectLinkCategory('https://gist.github.com/a/1'), 'github');
  });

  test('글자만 겹치는 일반 사이트는 기타', () {
    expect(detectLinkCategory('https://digital.securities.miraeasset.com/x'), 'etc');
    expect(detectLinkCategory('https://www.rodemtax.com/calc_fee'), 'etc');
    expect(detectLinkCategory('https://dreamina.capcut.com/ai-tool/work/1'), 'etc');
    expect(detectLinkCategory('https://notyoutube.com/a'), 'etc');
  });
}
