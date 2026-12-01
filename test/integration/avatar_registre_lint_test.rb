require "test_helper"

# LE REGISTRE DES AVATARS — un seul rendu, et la probe qui NOMME les vues qui
# le contrefont.
#
# `shared/_avatar` (#76, #254) rend l'image uploadée quand elle existe, sinon
# les initiales sur pastille — « point de propagation universel », dit son
# en-tête. Or cinq vues fabriquaient leur propre pastille d'initiales avec un
# SECOND vocabulaire (`avatar_color` + `user_initials`, dashboard_helper) : la
# carte projet de l'accueil, le bloc « personnes actives », le fil d'activité,
# l'aperçu chat du dock, le My bar du layout. Résultat : la moitié de l'app
# montrait les visages, l'autre moitié des lettres — pour les MÊMES personnes
# (constat Michael, 2026-08-04). Une contrefaçon se propage par copie (le fil
# d'activité a hérité la sienne d'une extraction) ; seule une probe qui rougit
# arrête la copie.
#
# my_semisto/ est exclu AVEC RAISON : le portail parle à des Member (pas des
# User), avec son propre système complet (`my_semisto_avatar_*`, avatar_image
# géré) — un autre registre, pas une contrefaçon de celui-ci.
class AvatarRegistreLintTest < ActiveSupport::TestCase
  VUES = Dir[Rails.root.join("app/views/**/*.erb")]
    .reject { |f| f.include?("/my_semisto/") }
    .map { |f| Pathname.new(f) }.freeze

  test "aucune vue ne fabrique de pastille d'initiales hors du registre" do
    fautives = VUES.select { |f| f.read.match?(/\b(user_initials|avatar_color)\(/) }
                   .map { |f| f.relative_path_from(Rails.root).to_s }.sort

    assert_empty fautives,
      "Ces vues contrefont le registre des avatars : #{fautives.join(', ')}. " \
      'Remède : render "shared/avatar", user: …, size: "…" — ' \
      "l'image uploadée vient avec, le repli initiales aussi."
  end

  # Le vocabulaire parallèle ne doit pas survivre en helper : tant qu'il
  # existe, la prochaine vue pressée le rappellera.
  test "le vocabulaire parallèle des initiales est mort" do
    helpers = Dir[Rails.root.join("app/helpers/**/*.rb")].reject { |f| f.include?("my_semisto") }
    survivants = helpers.select { |f| File.read(f).match?(/def (user_initials|avatar_color)\b/) }
                        .map { |f| Pathname.new(f).relative_path_from(Rails.root).to_s }

    assert_empty survivants,
      "Le vocabulaire parallèle (user_initials / avatar_color) survit dans : #{survivants.join(', ')}. " \
      "Le registre a le sien (avatar_bg / avatar_initial) — un seul."
  end
end
