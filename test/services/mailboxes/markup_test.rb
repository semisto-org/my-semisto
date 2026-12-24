require "test_helper"

# What one writes in the Mail space, as it leaves and as it comes back from Gmail.
class Mailboxes::MarkupTest < ActiveSupport::TestCase
  JSON.parse(Rails.root.join("test/fixtures/files/mail_markup.json").read).fetch("examples").each do |example|
    test "#{example["name"]}: what the person receives, formatted and not" do
      markup = Mailboxes::Markup.new(example["body"])
      assert_equal example["html"], markup.to_html
      assert_equal example["text"], markup.to_text
    end

    test "#{example["name"]}: nothing is lost through Gmail" do
      once = from_html(Mailboxes::Markup.new(example["body"]).to_html)
      assert_equal example["text"].gsub(/ $/, ""), Mailboxes::Markup.new(once).to_text
      assert_equal once, from_html(Mailboxes::Markup.new(once).to_html)
    end
  end

  def from_html(html) = Mailboxes::MarkupFromHtml.new(html).to_s

  test "a draft written in Gmail: its lines, its lists, its links, its history" do
    assert_equal <<~TXT.strip, from_html(<<~HTML)
      Bonjour **Odile**,

      On passe *mardi* avec [\\[plan\\]](https://exemple.org/plan) :
      - des bottes
      - une bêche
         1. la **grande**
         2. la petite
      - des gants
      https://exemple.org/

      Camille
      > Le mar. 3 mars, Odile a écrit :
      > On vient quand ?
    TXT
      <div dir="ltr">Bonjour <b>Odile</b>,<div><br></div><div>On passe <i>mardi</i> avec <a href="https://exemple.org/plan">[plan]</a>&nbsp;:</div>
      <div><ul><li>des bottes</li><li>une bêche</li><ol><li>la <span style="font-weight:700">grande</span></li><li>la petite<br></li></ol><li><div>des gants</div></li></ul>
      <div><a href="https://exemple.org">https://exemple.org/</a></div></div><div><br></div>Camille</div>
      <blockquote class="gmail_quote"><div>Le mar. 3 mars, Odile a écrit :</div>On vient quand ?</blockquote>
    HTML
  end

  test "other programs: paragraphs, headings, tables, and signs that would be read as marks" do
    assert_equal "**Visite**\n\nUn\n\nDeux 2\\*3 \\*\\*\n\n\\- tiret\nA B\nC", from_html("<style>p{}</style><h2>Visite</h2><p>Un</p><p>Deux 2*3 **</p><p style='margin:0'>- tiret</p><table><tr><td>A</td><td>B</td></tr><tr><td>C</td></tr></table>")
    assert_equal "Pas **vraiment** gras", from_html(%(<b style="font-weight:normal">Pas <strong>vraiment </strong>gras</b>))
    assert_equal "- un deux\n- trois", from_html("<ul><li>un<br>deux</li><li><p>trois</p></li></ul>")
    assert_equal "[deux **mots**](https://exemple.org/%28a%29) [Odile](mailto:odile@exemple.org) piège", from_html(%(<a href="https://exemple.org/(a)">deux <b>mots</b></a> <a href="mailto:odile@exemple.org">Odile</a> <a href="javascript:alert(1)">piège</a>))
    assert_equal "", from_html("<div><br></div>")
    assert_equal "", from_html("<div>" * 2_000 + "trop")
  end
end
