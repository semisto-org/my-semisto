require "test_helper"

# Emails as they come: odd encodings, nested parts, names in every alphabet.
class MailboxesMessageParserTest < ActiveSupport::TestCase
  def parser(headers: {}, parts: [], labels: [], **options)
    Mailboxes::MessageParser.new({ "id" => "m1", "labelIds" => labels, "internalDate" => "1766500000000",
      "payload" => { "mimeType" => "multipart/mixed", "headers" => headers.map { |n, v| { "name" => n, "value" => v } }, "parts" => parts } }, **options)
  end

  def part(type, bytes, charset: "utf-8", **extra)
    { "partId" => "0", "mimeType" => type, "filename" => "", "headers" => [ { "name" => "Content-Type", "value" => "#{type}; charset=\"#{charset}\"" } ],
      "body" => { "size" => bytes.bytesize, "data" => Base64.urlsafe_encode64(bytes, padding: false) } }.merge(extra.transform_keys(&:to_s))
  end

  test "names and subjects encoded for the wire read normally" do
    m = parser(headers: { "From" => "=?UTF-8?B?SMOpbMOobmUgTWFyY2hhbA==?= <Helene@Ecole.exemple.org>", "Subject" => "=?ISO-8859-1?Q?For=EAt?=",
                          "To" => "\"Roy, Bastien\" <bastien@exemple.org>, nour@exemple.org", "Cc" => "Équipe Académie <equipe@exemple.org>" })
    assert_equal [ "Hélène Marchal", "helene@ecole.exemple.org" ], m.from.to_h.values
    assert_equal "Forêt", m.subject
    assert_equal [ [ "Roy, Bastien", "bastien@exemple.org" ], [ nil, "nour@exemple.org" ] ], m.to.map { |p| p.to_h.values }
    assert_equal [ "Équipe Académie", "equipe@exemple.org" ], m.cc.sole.to_h.values
  end

  test "an address no parser understands still gives its email" do
    assert_equal "x@exemple.org", parser(headers: { "From" => "Broken <<x@exemple.org> (" }).from.email
    assert_nil parser.from.email
  end

  test "a body in an old encoding is read through its header, a NUL never gets in" do
    assert_equal "Forêt", parser(parts: [ part("text/plain", "For\xEAt".b, charset: "iso-8859-1") ]).text
    assert_equal "Forêt", parser(parts: [ part("text/plain", "Forêt", charset: "iso-8859-1") ]).text, "already UTF-8 whatever the header says"
    assert_equal "ab", parser(parts: [ part("text/plain", "a\u0000b") ]).text
  end

  test "an email without a text version gives its text from the formatted one" do
    m = parser(parts: [ part("text/html", "<style>p{}</style><p>Bonjour,</p><p>À&nbsp;bientôt<br>Nour</p>") ])
    assert_equal "Bonjour,\nÀ bientôt\nNour", m.text
    assert_includes m.html, "<p>Bonjour,</p>"
  end

  test "a logo shown by the body is inline, a file is a file, a forwarded email is one too" do
    file = ->(id, name, type, headers) { { "partId" => id, "mimeType" => type, "filename" => name, "body" => { "size" => 10, "attachmentId" => "a#{id}" }, "headers" => headers.map { |n, v| { "name" => n, "value" => v } } } }
    m = parser(parts: [
      { "mimeType" => "multipart/related", "parts" => [ part("text/html", "<img src=cid:logo>"), file.call("1", "logo.png", "image/png", { "Content-ID" => "<logo>" }) ] },
      file.call("2", "plan.pdf", "application/pdf", { "Content-Disposition" => "attachment", "Content-ID" => "<x>" }),
      file.call("3", "", "message/rfc822", {})
    ])
    assert_equal [ [ "logo.png", true ], [ "plan.pdf", false ], [ "email.eml", false ] ], m.attachments.map { |a| [ a.filename, a.inline ] }
    assert_equal "logo", m.attachments.first.content_id
  end

  test "a very long body is fetched apart, a monstrous one is left out" do
    long = part("text/html", "").merge("body" => { "size" => 1000, "attachmentId" => "big" })
    assert_equal "<p>long</p>", parser(parts: [ long ], fetch_body: ->(id) { "<p>long</p>" if id == "big" }).html
    huge = part("text/html", "x" * (Mailboxes::MessageParser::HTML_MAX + 1))
    assert_nil parser(parts: [ huge ]).html
  end

  test "replying needs the whole chain of references" do
    m = parser(headers: { "References" => "<a@x> <b@x>", "In-Reply-To" => "<b@x>", "List-ID" => "La lettre <lettre.exemple.org>" })
    assert_equal "<a@x> <b@x>", m.references
    assert_equal "lettre.exemple.org", m.list_id
  end
end
