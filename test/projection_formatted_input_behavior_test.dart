import 'dart:isolate';

import 'package:test/test.dart';
import 'package:trelis/src/projection_formatted_inputs.dart';

void main() {
  test('port grammar is strict and zero remains an explicit opt-in', () {
    final input = ProjectionPortInput('Port');
    expect(input.parse('443'), 443);
    for (final value in ['0', '-1', '+1', '1,000', '1.0', '65536', '']) {
      expect(input.parse(value), isNull, reason: value);
    }
    expect(ProjectionPortInput('Port', allowZero: true).parse('0'), 0);
  });

  test('IP parsing preserves spelling, host bits, prefix and zone', () {
    final plain = ProjectionIPAddressInput('Address');
    for (final value in [
      '127.1',
      '01.2.3.4',
      '256.1.1.1',
      'example.com',
      '[::1]',
      '::1/128',
      'fe80::1%eth0',
      '::ffff:192.168.01.1',
    ]) {
      expect(plain.parse(value), isNull, reason: value);
    }
    for (final value in ['::', '2001:db8::1', '::ffff:192.0.2.1']) {
      expect(plain.parse(value), isNotNull, reason: value);
    }

    final cidr = ProjectionIPAddressInput('Address', cidr: true);
    for (final value in ['192.0.2.1/33', '::1/129', '::1', '::1/-1']) {
      expect(cidr.parse(value), isNull, reason: value);
    }
    final hostBits = cidr.parse('192.0.2.7/24')!;
    expect(hostBits.spelling, '192.0.2.7/24');
    expect(hostBits.address.address, '192.0.2.7');
    expect(hostBits.prefixLength, 24);

    final scoped = ProjectionIPAddressInput(
      'Address',
      cidr: true,
      scoped: true,
    ).parse('fe80::1%eth0/64')!;
    expect(scoped.zone, 'eth0');
    expect(scoped.spelling, 'fe80::1%eth0/64');
    expect(scoped.prefixLength, 64);
  });

  test('URL validation enforces scheme, authority, ASCII syntax and IDNA', () {
    final input = ProjectionURLInput('URL', allowedSchemes: {'https'});
    const error =
        'Enter a valid absolute URL with an allowed scheme and no user information.';
    for (final value in [
      'https://user:secret@example.com/',
      'https://@example.com/',
      'https:example.com',
      'https://example.com/%xx',
      'https://example.com/a b',
      'https://example.com\\foo',
      'https://example.com:99999/',
      'https://a\u200db.example/',
      'https://xn--.example/',
      'https://-bad.example/',
    ]) {
      expect(input.validate(value), error, reason: value);
    }
    for (final value in [
      'https://example.com/?a=b@c',
      'https://fa\u0308.de/',
      'https://faß.de/',
      'https://xn--fa-hia.de/',
      'https://bücher.example/',
    ]) {
      expect(input.validate(value), isNull, reason: value);
    }
    expect(
      ProjectionURLInput.interpretationOf('https://faß.de/'),
      'Host interpretation -- Unicode: faß.de; ASCII: xn--fa-hia.de.',
    );
  });

  test('email validation covers SMTP grammar, IDNA, literals and SMTPUTF8', () {
    final ascii = ProjectionEmailInput('Email');
    for (final value in [
      'Case+tag@bücher.example',
      'x@[192.0.2.1]',
      'x@[IPv6:2001:db8::1]',
      '"a@b"@example.com',
    ]) {
      expect(ascii.validate(value), isNull, reason: value);
    }
    for (final value in [
      'Name <x@example.com>',
      'x@example.com, y@example.com',
      'a..b@example.com',
      'é@example.com',
      'x@-bad.example',
      '${'a' * 65}@example.com',
      'x@[192.0.2.999]',
    ]) {
      expect(ascii.validate(value), isNotNull, reason: value);
    }
    expect(
      ProjectionEmailInput('Email', smtpUtf8: true).validate('é@example.com'),
      isNull,
    );
    expect(
      ProjectionEmailInput.interpretationOf('user@faß.de'),
      'Domain interpretation -- Unicode: faß.de; ASCII: xn--fa-hia.de.',
    );
    expect(
      ProjectionEmailInput.interpretationOf('user@[192.168.0.1]'),
      'Transport address literal: [192.168.0.1].',
    );
  });

  test('URL and email validation are isolate-safe pure behavior', () async {
    final results = await Future.wait([
      for (var i = 0; i < 20; i++) ...[
        Isolate.run(
          () => ProjectionURLInput(
            'URL',
            allowedSchemes: {'https'},
          ).validate('https://faß.de/$i'),
        ),
        Isolate.run(
          () => ProjectionEmailInput('Email').validate('user$i@bücher.example'),
        ),
      ],
    ]);
    expect(results, everyElement(isNull));
  });
}
