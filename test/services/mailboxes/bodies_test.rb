require "test_helper"

# What the Mail space shows of an email written by a stranger.
class MailBodiesTest < ActiveSupport::TestCase
  def html(source, **options) = Mailboxes::HtmlBody.new(source, **options).to_s
  def page(source, **options) = Nokogiri::HTML5(html(source, **options))

  test "nothing that runs, sends or loads a page goes through" do
    out = html(<<~HTML)
      <p onclick="steal()">Bonjour <script>alert(1)</script><a href="javascript:alert(1)">ici</a> <a href=" https://exemple.org/a " onmouseover="x()">là</a></p>
      <form action="https://exemple.org"><input name="password"><button>Valider</button></form>
      <iframe src="https://exemple.org"></iframe><object data="x"></object><svg onload="x()"><script>1</script></svg><meta http-equiv="refresh" content="0;url=https://exemple.org">
      <base href="https://exemple.org"><link rel="stylesheet" href="https://exemple.org/x.css"><img src="x" onerror="alert(1)"><style>p{color:red}</style></style><script>2</script>
    HTML
    %w[<script onclick onmouseover onerror onload javascript: <form <input <button <iframe <object <svg refresh <base <link].each { |bad| assert_not_includes out, bad }
    doc = Nokogiri::HTML5(out)
    assert_equal [ nil, "https://exemple.org/a" ], doc.css("a").map { |a| a["href"] }
    assert_equal [ "_blank", "noopener noreferrer" ], %w[target rel].map { |k| doc.css("a").last[k] }
    assert_includes doc.at_css("style").text, "color:red"
    assert_includes doc.at_css("meta[http-equiv]")["content"], "default-src 'none'"
  end

  test "a style sheet cannot close itself and open something else" do
    out = html("<p>a</p><style>p{}</sty<!-- -->le><img src=x onerror=alert(1)></style>")
    assert_empty Nokogiri::HTML5(out).css("[onerror], script")
    assert_equal 1, out.scan(/<style>/).size
  end

  test "pictures: ours, theirs, and the pixel that spies" do
    doc = page('<p>a</p><img src="cid:logo%40x"><img src="cid:gone"><img src="https://exemple.org/a.png"><img src="https://exemple.org/p.gif" width="1" height="1"><img src="file:///x">',
               attachment_url: ->(id) { "/api/v1/mail/attachments/7" if id == "logo@x" })
    assert_equal [ "/api/v1/mail/attachments/7", "https://exemple.org/a.png" ], doc.css("img").map { |i| i["src"] }
    assert_equal [ "no-referrer" ], doc.css("img").map { |i| i["referrerpolicy"] }.uniq
  end

  test "the history a reply drags along is folded, a forwarded message is not" do
    gmail = page('<div>Merci !</div><br><div class="gmail_quote"><div class="gmail_attr">Le lun. Camille a écrit :</div><blockquote>Avant</blockquote></div>')
    assert_equal "Avant", gmail.at_css("details.ms-quote blockquote").text
    assert_equal "Merci !", gmail.at_css("body > div").text
    assert_nil gmail.at_css("body > br")

    outlook = page('<div>Merci !</div><div id="divRplyFwdMsg">De : Camille</div><div>Avant</div>')
    assert_equal "De : CamilleAvant", outlook.css("details.ms-quote > div").map(&:text).join

    assert_nil page('<div>Pour info</div><div class="gmail_quote"><div>---------- Forwarded message ---------</div><p>Le devis</p></div>').at_css("details")
    assert_nil page('<div class="gmail_quote"><p>Tout est là</p></div>').at_css("details")
  end

  test "an empty body says so, and an Outlook tag leaves its words" do
    assert_nil Mailboxes::HtmlBody.new("<div><br></div>").to_s
    assert_includes html("<p><o:p>Bonjour</o:p></p>"), "<p>Bonjour</p>"
  end

  test "plain text: what was written, and the history" do
    body = Mailboxes::TextBody.new("Oui, volontiers.\n\nLe lun. 21 déc. 2026 à 10:12, Camille <c@exemple.org>\na écrit :\n\n> On se voit ?\n> Camille")
    assert_equal "Oui, volontiers.", body.text
    assert_match(/\ALe lun.*> Camille\z/m, body.quoted)

    between = "> On se voit ?\nOui\n> Où ?\nChez moi"
    assert_equal [ between, nil ], Mailboxes::TextBody.new(between).then { |b| [ b.text, b.quoted ] }
    assert_equal "Le jardin est prêt.", Mailboxes::TextBody.new("Le jardin est prêt.").text
    only = Mailboxes::TextBody.new("> tout est cité")
    assert_equal [ "> tout est cité", nil ], [ only.text, only.quoted ]
  end

  test "a sentence just above the introduction stays in the text" do
    body = Mailboxes::TextBody.new("Bonjour,\n\nOn commence quand ?\n\nLe lun. 21 déc. 2026 à 9:00, Wallonie\n<wallonie@exemple.org> a écrit :\n> Bonjour")
    assert_equal [ "Bonjour,\n\nOn commence quand ?", true ], [ body.text, body.quoted.start_with?("Le lun.") ]
  end
end
