require "test_helper"

# ── #1309 — LE PIN LEXXY POINTE SUR LE GEM, ET RIEN D'AUTRE ──────────────────
#
# Lexxy ne passe PAS par npm : son JS et son CSS vivent dans le gem
# (`lexxy-<version>/app/assets/javascript/lexxy.min.js` et
# `app/assets/stylesheets/lexxy.css`), et Propshaft les sert depuis là. Le pin
# `pin "lexxy", to: "lexxy.min.js"` de `config/importmap.rb` et les
# `stylesheet_link_tag "lexxy"` des quatre layouts reposent donc sur une
# convention de NOM de fichier interne au gem — que rien, côté application, ne
# tient.
#
# À chaque montée de version (0.9.31 → 0.9.32 ici), la question « le pin
# pointe-t-il toujours sur l'asset du gem ? » se repose, et elle se VÉRIFIE : un
# renommage en amont ne casserait rien au démarrage, ne ferait rougir aucun test
# de rendu — il rendrait simplement l'éditeur inerte au navigateur, sur TOUS les
# écrans à la fois (pings, chat, messages, docs, notes de séance). Ce banc-ci
# transforme ce silence en rouge.
#
# On vérifie l'ORIGINE, pas seulement l'existence : un `lexxy.min.js` qui se
# résoudrait depuis `app/assets` ou `vendor/javascript` serait une copie figée,
# muette au prochain bump — exactement ce que le projet ne veut pas.
class LexxyAssetsTest < ActiveSupport::TestCase
  RACINE_DU_GEM = Gem.loaded_specs.fetch("lexxy").full_gem_path.freeze

  test "le pin importmap `lexxy` vise bien lexxy.min.js" do
    pin = Rails.application.importmap.packages["lexxy"]

    assert pin, "le pin `lexxy` a disparu de config/importmap.rb"
    assert_equal "lexxy.min.js", pin.path
  end

  test "lexxy.min.js et lexxy.css se résolvent depuis le gem lexxy" do
    %w[lexxy.min.js lexxy.css].each do |logique|
      asset = Rails.application.assets.load_path.find(logique)

      assert asset, "Propshaft ne trouve plus #{logique} — le gem a-t-il changé de disposition ?"
      assert asset.path.to_s.start_with?(RACINE_DU_GEM),
        "#{logique} est servi depuis #{asset.path} au lieu du gem (#{RACINE_DU_GEM}) : " \
        "une copie locale ne suivra pas la prochaine montée de version"
    end
  end

  # Les trois feuilles qu'agrège `lexxy.css` : le gem les sert séparément, et
  # `app/assets/stylesheets/chat_editor.css` surcharge leurs variables
  # `--lexxy-*`. Leur disparition changerait l'apparence de l'éditeur partout
  # sans qu'aucun test de rendu ne bronche.
  test "les feuilles de style du gem sont toutes servies" do
    %w[lexxy-variables.css lexxy-editor.css lexxy-content.css].each do |feuille|
      asset = Rails.application.assets.load_path.find(feuille)

      assert asset, "#{feuille} n'est plus servie par le gem lexxy"
      assert asset.path.to_s.start_with?(RACINE_DU_GEM), "#{feuille} ne vient plus du gem"
    end
  end
end
