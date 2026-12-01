require "test_helper"
require "rails/dom/testing"

# ── #1376 — UN MESSAGE D'ÉCHEC DANS LE HASH DE COMPARAISON EST UN MESSAGE PERDU
#
# `assert_select` prend son message d'échec en TROISIÈME ARGUMENT POSITIONNEL.
# Glissé dans le hash de comparaison, il est avalé sans un mot :
#
#   assert_select "sel", { count: 1 }, "mon message"       # ✅ affiché
#   assert_select "sel", count: 1, message: "mon message"  # ❌ perdu
#
# À la source (`rails-dom-testing`, `html_selector.rb`), `extract_equality_tests`
# fait `case comparator = @values.shift` → `when Hash then comparisons =
# comparator` : TOUT le hash part dans `comparisons`, y compris une clé
# `:message` qui n'y est jamais relue — seules `:text`, `:html`, `:count`,
# `:minimum`, `:maximum` et `:strict` le sont. Juste après, `@message =
# @values.shift` ne trouve plus rien à prendre, et `@message ||=
# content_mismatch` retombe sur le message générique.
#
# Ni erreur ni avertissement : le garde-fou de la gem (`raise ArgumentError,
# "Last argument was a Hash…"`) ne se déclenche que si un hash est passé en
# TROISIÈME position, pas quand `:message` est niché dans le DEUXIÈME.
#
# L'assertion, elle, reste juste — `count:`/`minimum:` sont honorés, aucun test
# ne passe à tort. Ce qui est perdu, c'est le DIAGNOSTIC : le jour où l'une de
# ces assertions casse, on lit « Expected exactly 1 element, found 0 » au lieu de
# la phrase qui NOMME ce qui a disparu. Dix occurrences dormaient ainsi au
# moment de #1376, dont une interpolée par type de recordable
# (`"#{type} : ••• absent"`) dans une boucle : sans elle, l'échec ne disait même
# pas QUEL recordable avait perdu son menu.
#
# La faute ne se voit pas à la relecture et ne coûte rien tant que le test est
# vert — c'est exactement le profil d'un motif qui revient. D'où cette sonde.
#
# CE QU'ELLE N'ATTRAPE PAS, et c'est assumé : un `assert_select` étalé sur
# plusieurs lignes dont le `message:` tomberait sur une ligne à lui (aucun dans
# le dépôt) ; et les autres helpers de la même famille (`assert_dom`,
# `assert_select_email`), hors périmètre de #1376 — aucune occurrence non plus
# au moment de l'écrire.
class MessageAssertSelectTest < ActiveSupport::TestCase
  include Rails::Dom::Testing::Assertions::SelectorAssertions

  # `message:` porté par un `assert_select`, sur la même ligne. La clé n'a de
  # sens nulle part dans les arguments de ce helper : partout où elle apparaît,
  # elle est avalée. L'ancrage en début de ligne écarte d'un coup les
  # commentaires qui CITENT la forme interdite — ce fichier en est plein — et
  # `[^#]` fait le reste pour un commentaire de fin de ligne.
  MESSAGE_DANS_LE_HASH = /^\s*assert_select\b[^#]*,\s*message:/

  test "aucun assert_select ne passe son message d'échec dans le hash de comparaison" do
    assert_empty fautifs, <<~MSG
      `assert_select` prend son message d'échec en TROISIÈME ARGUMENT POSITIONNEL.
      Une clé `message:` posée dans le hash de comparaison part dans `comparisons`,
      n'y est jamais relue, et l'assertion retombe sur le message générique — sans
      erreur ni avertissement (#1376).

      Écrire le hash accolé et le message après :
        assert_select "sel", { count: 1 }, "ce que l'absence signifie"

      #{fautifs.join("\n")}
    MSG
  end

  # La sonde ne vaut que si elle sait reconnaître la faute : on le vérifie sur
  # des littéraux, sans toucher au disque.
  test "la règle distingue le message avalé du message positionnel" do
    assert_match MESSAGE_DANS_LE_HASH, %q(assert_select "[data-testid=x]", count: 0, message: "perdu")
    assert_match MESSAGE_DANS_LE_HASH, %q(assert_select "h2 a", text: "Hiver", count: 1, message: "perdu")
    refute_match MESSAGE_DANS_LE_HASH, %q(assert_select "[data-testid=x]", { count: 0 }, "affiché")
    refute_match MESSAGE_DANS_LE_HASH, %q(assert_select "[data-testid=x]", 1, "affiché")
    refute_match MESSAGE_DANS_LE_HASH, %q(assert_select "[data-testid=x]")
    # Un commentaire qui cite la forme interdite n'est pas du code.
    refute_match MESSAGE_DANS_LE_HASH, %q(  # jamais : assert_select "sel", count: 1, message: "perdu")
    refute_match MESSAGE_DANS_LE_HASH, %q(assert_select "sel", { count: 1 }, "affiché" # pas message: ici)
  end

  # Et la règle ne vaut que si le fait qu'elle invoque est vrai : on le prouve
  # sur la gem elle-même, pas sur une lecture de son code. Si une version future
  # de `rails-dom-testing` se met à honorer `message:`, ce test rougit — et c'est
  # le signal qu'on peut relâcher la règle, pas un défaut du dépôt.
  test "le message glissé dans le hash est bien avalé par rails-dom-testing" do
    avale = assert_raises(Minitest::Assertion) do
      assert_select "p", count: 2, message: "CE MESSAGE EST PERDU"
    end
    refute_includes avale.message, "CE MESSAGE EST PERDU"

    positionnel = assert_raises(Minitest::Assertion) do
      assert_select "p", { count: 2 }, "CE MESSAGE EST VISIBLE"
    end
    assert_includes positionnel.message, "CE MESSAGE EST VISIBLE"
  end

  private
    # Ce fichier-ci CITE la forme interdite pour la reconnaître : il s'exclut.
    def fautifs
      @fautifs ||= (Dir[Rails.root.join("test/**/*.rb")] - [ __FILE__ ]).flat_map do |chemin|
        File.readlines(chemin).each_with_index.filter_map do |ligne, i|
          "#{Pathname.new(chemin).relative_path_from(Rails.root)}:#{i + 1} — #{ligne.strip}" if ligne.match?(MESSAGE_DANS_LE_HASH)
        end
      end
    end

    # De quoi faire échouer un `assert_select` pour de vrai : un document à un
    # seul `<p>`, là où les deux assertions ci-dessus en demandent deux.
    def document_root_element
      Nokogiri::HTML::Document.parse("<html><body><p>une seule</p></body></html>").root
    end
end
