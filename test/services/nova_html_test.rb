require "test_helper"

# ISC-617 — la prose markdown léger de Nova devient du HTML ActionText propre :
# titres, listes, citations, paragraphes ; l'inline (gras, code, échappement)
# vient de ChatFormattingHelper — une seule grammaire Nova dans l'app.
class NovaHtmlTest < ActiveSupport::TestCase
  test "titres, paragraphes, listes et gras" do
    html = NovaHtml.format("## Objet\n\nPremier paragraphe **fort**.\n\n- point un\n- point deux\n\n1. un\n2. deux")
    assert_includes html, "<h2>Objet</h2>"
    assert_includes html, "<p>Premier paragraphe <strong>fort</strong>.</p>"
    assert_includes html, "<ul><li>point un</li><li>point deux</li></ul>"
    assert_includes html, "<ol><li>un</li><li>deux</li></ol>"
  end

  test "bloc de citation" do
    assert_includes NovaHtml.format("> la base Pereniah\n> article 3"), "<blockquote>"
  end

  test "les sauts de ligne simples d'un paragraphe deviennent des br" do
    assert_includes NovaHtml.format("ligne un\nligne deux"), "ligne un<br>ligne deux"
  end

  test "le HTML du modèle est échappé, jamais interprété" do
    html = NovaHtml.format("<script>alert(1)</script>\n\n- <b>gras sauvage</b>")
    refute_includes html, "<script>"
    assert_includes html, "&lt;script&gt;"
    refute_includes html, "<b>"
  end

  test "vide reste vide" do
    assert_equal "", NovaHtml.format(nil)
    assert_equal "", NovaHtml.format("  \n ")
  end
end
