///|
test "mask_sensitive hides mobile idcard and named secrets" {
  assert_eq(
    @core.mask_sensitive(b"phone=13812345678", []),
    b"phone=138****5678",
  )
  assert_eq(
    @core.mask_sensitive(b"user 13812345678 logged in", []),
    b"user 138****5678 logged in",
  )
  // Non-mobile 11-digit runs and 12-digit numbers stay intact.
  assert_eq(
    @core.mask_sensitive(b"ref=23456789011 x=138123456789", []),
    b"ref=23456789011 x=138123456789",
  )
  assert_eq(
    @core.mask_sensitive(b"idcard=11010119900307777X", []),
    b"idcard=110***********777X",
  )
  assert_eq(
    @core.mask_sensitive(b"idcard=110101900307777", []),
    b"idcard=110********7777",
  )
  assert_eq(
    @core.mask_sensitive(b"token=sk-live-abc123", []),
    b"token=[REDACTED]",
  )
  assert_eq(
    @core.mask_sensitive(b"API_KEY=abcd1234", []),
    b"API_KEY=[REDACTED]",
  )
  assert_eq(
    @core.mask_sensitive(b"password=hunter2 ok=1", []),
    b"password=[REDACTED] ok=1",
  )
}

///|
test "mask_sensitive hides bearer jwt and long hex" {
  assert_eq(
    @core.mask_sensitive(b"Authorization=Bearer eyJhbGciOiJ.eyJzdWIi.sig", []),
    b"Authorization=[REDACTED] [REDACTED]",
  )
  assert_eq(
    @core.mask_sensitive(b"Bearer sk-live-abcdef123 tail", []),
    b"Bearer [REDACTED] tail",
  )
  assert_eq(
    @core.mask_sensitive(b"jwt=eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.SflKxw", []),
    b"jwt=[REDACTED]",
  )
  assert_eq(
    @core.mask_sensitive(
      b"sha=e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
      [],
    ),
    b"sha=[REDACTED]",
  )
  // Short hex, UUID segments and 19-digit epoch nanoseconds stay intact.
  assert_eq(
    @core.mask_sensitive(
      b"id=deadbeef req=550e8400-e29b-41d4-a716-446655440000",
      [],
    ),
    b"id=deadbeef req=550e8400-e29b-41d4-a716-446655440000",
  )
  assert_eq(
    @core.mask_sensitive(b"ns=1762400000123456789", []),
    b"ns=1762400000123456789",
  )
}

///|
test "mask_sensitive honors extra names and preserves other bytes" {
  assert_eq(
    @core.mask_sensitive(b"order_no=10086 ok=1", [b"order_no"]),
    b"order_no=[REDACTED] ok=1",
  )
  assert_eq(
    @core.mask_sensitive(b"Order_No=10086", [b"order_no"]),
    b"Order_No=[REDACTED]",
  )
  // Empty value segment stays as-is; unrelated text is verbatim.
  assert_eq(
    @core.mask_sensitive(b"token= level=error msg=ok 123", []),
    b"token= level=error msg=ok 123",
  )
  assert_eq(@core.mask_sensitive(b"plain text", []), b"plain text")
  assert_eq(@core.mask_sensitive(b"", []), b"")
}

///|
test "mask_sensitive handles JSON fields and provider secret prefixes" {
  assert_eq(
    @core.mask_sensitive(
      b"{\"token\":\"sk-abcdefghijklmnop\",\"password\":\"p@ss\"}",
      [],
    ),
    b"{\"token\":\"[REDACTED]\",\"password\":\"[REDACTED]\"}",
  )
  assert_eq(
    @core.mask_sensitive(b"{\"token\": \"abc def\"}", []),
    b"{\"token\": \"[REDACTED]\"}",
  )
  assert_eq(
    @core.mask_sensitive(b"note=sk-abcdefghijklmnop", []),
    b"note=[REDACTED]",
  )
  assert_eq(
    @core.mask_sensitive(b"key=AKIAABCDEFGHIJKLMNOP", []),
    b"key=[REDACTED]",
  )
  assert_eq(
    @core.mask_sensitive(b"gh=ghp_abcdefghijklmnopqrstuvwx", []),
    b"gh=[REDACTED]",
  )
  // Ordinary hyphenated identifiers are untouched.
  assert_eq(
    @core.mask_sensitive(b"task=disk-usage-report-2026", []),
    b"task=disk-usage-report-2026",
  )
}

///|
test "mask_sensitive covers 18-digit numeric IDs and Luhn cards" {
  // The common 18-digit national-ID shape whose check digit is a number
  // (not X) — previously landed in plaintext.
  assert_eq(
    @core.mask_sensitive(b"id=110101199001011234", []),
    b"id=110***********1234",
  )
  // A 16-digit run passing the Luhn checksum is a payment card.
  assert_eq(
    @core.mask_sensitive(b"card=4111111111111111", []),
    b"card=411*********1111",
  )
  // A 16-digit run failing Luhn (e.g. an order id) stays intact.
  assert_eq(
    @core.mask_sensitive(b"order=1234567812345678", []),
    b"order=1234567812345678",
  )
  // Inside JSON strings the same shapes are masked.
  assert_eq(
    @core.mask_sensitive(b"{\"card\":\"4111111111111111\"}", []),
    b"{\"card\":\"411*********1111\"}",
  )
}

///|
test "mask handles compound secret names and CN mobile shapes (2.4)" {
  // Compound field names: the secret suffix follows a separator, not a letter.
  assert_eq(
    @core.mask_sensitive(b"access_token=abcd1234", []),
    b"access_token=[REDACTED]",
  )
  assert_eq(
    @core.mask_sensitive(b"user_password=hunter2", []),
    b"user_password=[REDACTED]",
  )
  assert_eq(
    @core.mask_sensitive(b"db_password=secret123", []),
    b"db_password=[REDACTED]",
  )
  assert_eq(
    @core.mask_sensitive(b"client_secret=cs_abc", []),
    b"client_secret=[REDACTED]",
  )
  assert_eq(
    @core.mask_sensitive(b"refresh_token=rt_abc", []),
    b"refresh_token=[REDACTED]",
  )
  assert_eq(
    @core.mask_sensitive(b"x-api-key: abcd", []),
    b"x-api-key: [REDACTED]",
  )
  // CN mobile shapes that were 13-digit or split runs before.
  assert_eq(
    @core.mask_sensitive(b"phone=+8613812345678", []),
    b"phone=+86138****5678",
  )
  assert_eq(
    @core.mask_sensitive(b"mobile=138-1234-5678", []),
    b"mobile=138****5678",
  )
  assert_eq(
    @core.mask_sensitive(b"intl 86 138 1234 5678 end", []),
    b"intl 86 138****5678 end",
  )
  assert_eq(@core.mask_sensitive(b"8613812345678", []), b"86138****5678")
  // Lookalikes must not be redacted (a non-secret counter / longer word).
  assert_eq(@core.mask_sensitive(b"token_count=5", []), b"token_count=5")
  assert_eq(@core.mask_sensitive(b"mytoken=abc", []), b"mytoken=abc")
}
