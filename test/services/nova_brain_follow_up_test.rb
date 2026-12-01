require "test_helper"

# #753 — le CADRAGE donné au modèle sur un fil suivi. `NovaBrain.run` ouvrait
# toujours par « Réponds au dernier message qui te mentionne » : sur un
# follow-up, ce message ne la mentionne justement pas. Un cadrage faux produit
# une réponse fausse — d'où `addressed:`.
class NovaBrainFollowUpTest < ActiveSupport::TestCase
  # On intercepte l'appel HTTP : ce qui est éprouvé ici est le TEXTE envoyé,
  # pas la réponse du modèle.
  def with_capture
    captured = {}
    original = NovaBrain.method(:post)
    NovaBrain.define_singleton_method(:post) do |_key, body, **_kw|
      captured[:body] = body
      { "content" => [ { "type" => "text", "text" => "ok" } ], "stop_reason" => "end_turn" }
    end
    yield captured
  ensure
    NovaBrain.define_singleton_method(:post, original)
  end

  def intro_of(captured)
    contenu = captured[:body][:messages].first[:content]
    contenu.is_a?(String) ? contenu : contenu.find { |b| b[:type] == "text" }[:text]
  end

  test "adressée : l'intro dit de répondre au message qui la mentionne" do
    with_capture do |captured|
      NovaBrain.run("clef", "fais ceci", "contexte", nil, "sys", [], nil, addressed: true)
      assert_includes intro_of(captured), "Réponds au dernier message qui te mentionne"
      assert_not_includes intro_of(captured), NovaBrain::SILENCE
    end
  end

  test "en suivi : l'intro dit qu'elle suit, que ça ne la vise pas forcément, et comment se taire" do
    with_capture do |captured|
      NovaBrain.run("clef", "ok pour moi", "contexte", nil, "sys", [], nil, addressed: false)
      intro = intro_of(captured)
      assert_includes intro, "Tu SUIS ce fil"
      assert_includes intro, "pas forcément adressé"
      assert_includes intro, NovaBrain::SILENCE
      assert_not_includes intro, "Réponds au dernier message qui te mentionne",
        "laisser cette phrase serait mentir au modèle"
    end
  end

  test "le défaut reste « adressée » — les autres appelants ne changent pas" do
    with_capture do |captured|
      NovaBrain.run("clef", "fais ceci", "contexte", nil, "sys")
      assert_includes intro_of(captured), "Réponds au dernier message qui te mentionne"
    end
  end
end
