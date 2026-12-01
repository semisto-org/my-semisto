require "test_helper"

# #1063 (ISC-965) — LA REPRISE DE `users.name`, MESURÉE SUR LES QUATRE CAS.
#
# Michael a saisi ces valeurs à la main : le découpage est une lecture d'un
# champ humain, pas une conversion sûre. Ce banc tient les trois propriétés qui
# rendent cette lecture réparable — les quatre formes de nom qui existent
# vraiment en base, l'idempotence (rejouer ne repasse jamais sur une correction
# faite à l'écran), et le rapport lisible qu'on colle dans la PR.
#
# Tout passe par du SQL brut, parce que `name` est dans `ignored_columns` : le
# modèle ne connaît plus l'attribut, et c'est précisément ce qu'on veut vérifier
# — une reprise qui dépendrait de la forme du modèle serait une reprise qu'on ne
# pourrait plus rejouer dans six mois.
class UserNameBackfillTest < ActiveSupport::TestCase
  def poser_ancien_nom!(user, nom)
    ActiveRecord::Base.connection.update(
      ActiveRecord::Base.sanitize_sql_array(
        [ "UPDATE users SET name = ?, first_name = NULL, last_name = NULL WHERE id = ?", nom, user.id ]
      )
    )
  end

  def compte!(email, ancien_nom)
    user = User.create!(email_address: email, password: "password-1063")
    poser_ancien_nom!(user, ancien_nom)
    user
  end

  setup do
    # Les quatre cas que la stratégie de test de l'issue nomme.
    @simple   = compte!("simple-1063@terranova.test", "Michael Brasseur")
    @compose  = compte!("compose-1063@terranova.test", "Marie-Claire Van den Berg")
    @sans_espace = compte!("nova-1063@terranova.test", "Nova")
    @sans_nom = compte!("vide-1063@terranova.test", nil)
    @miens = [ @simple, @compose, @sans_espace, @sans_nom ]
  end

  def lignes_a_moi(rapport) = rapport.select { |l| @miens.map(&:id).map(&:to_s).include?(l.id.to_s) }

  test "les quatre formes de nom se reprennent correctement" do
    UserNameBackfill.perform!

    assert_equal [ "Michael", "Brasseur" ], [ @simple.reload.first_name, @simple.last_name ]
    assert_equal [ "Marie-Claire", "Van den Berg" ], [ @compose.reload.first_name, @compose.last_name ]
    assert_equal [ "Nova", nil ], [ @sans_espace.reload.first_name, @sans_espace.last_name ]
    assert_equal [ nil, nil ], [ @sans_nom.reload.first_name, @sans_nom.last_name ]
  end

  test "Nova garde son nom : prénom seul, nom vide, et « Nova » à l'écran" do
    UserNameBackfill.perform!
    assert_equal "Nova", @sans_espace.reload.display_name
    assert_equal "Nova", @sans_espace.full_name
  end

  test "un compte sans nom ne se replie pas sur une chaîne vide" do
    UserNameBackfill.perform!
    assert_equal "vide-1063@terranova.test", @sans_nom.reload.display_name
    assert_nil @sans_nom.composed_name
  end

  test "la reprise est IDEMPOTENTE : la rejouer ne change rien" do
    UserNameBackfill.perform!
    avant = @miens.map { |u| [ u.reload.first_name, u.last_name ] }

    UserNameBackfill.perform!
    assert_equal avant, @miens.map { |u| [ u.reload.first_name, u.last_name ] }
  end

  test "rejouer ne repasse JAMAIS sur une correction faite à l'écran" do
    UserNameBackfill.perform!
    # Michael relit le découpage et corrige : « Van den Berg » était en fait
    # « Van », le reste étant un second prénom. C'est exactement le geste que la
    # PR lui laisse ; la reprise ne doit pas l'effacer au prochain passage.
    @compose.update!(first_name: "Marie-Claire Anne", last_name: "Van den Berg")

    UserNameBackfill.perform!
    assert_equal [ "Marie-Claire Anne", "Van den Berg" ], [ @compose.reload.first_name, @compose.last_name ]
  end

  test "le rapport nomme l'ancien nom, les deux moitiés et l'état de chaque compte" do
    rapport = lignes_a_moi(UserNameBackfill.rapport)

    michael = rapport.find { |l| l.email == @simple.email_address }
    assert_equal [ "Michael Brasseur", "Michael", "Brasseur", "repris" ],
                 [ michael.ancien, michael.prenom, michael.nom, michael.etat ]

    vide = rapport.find { |l| l.email == @sans_nom.email_address }
    assert_equal "sans nom (rien à reprendre)", vide.etat
  end

  test "le rapport signale ce qui est déjà posé plutôt que de le reprendre" do
    UserNameBackfill.perform!
    rapport = lignes_a_moi(UserNameBackfill.rapport)
    assert_equal [ "déjà posé (intact)" ], rapport.map(&:etat).uniq - [ "sans nom (rien à reprendre)" ]
  end

  test "le rapport se rend en texte, une ligne par compte" do
    texte = UserNameBackfill.to_text(lignes_a_moi(UserNameBackfill.rapport))
    assert_equal 4, texte.lines.size
    assert_match(/Michael Brasseur\s+→ Michael\s+\/ Brasseur/, texte)
    assert_match(/Nova\s+→ Nova\s+\/ ∅/, texte)
    assert_match(/∅\s+→ ∅\s+\/ ∅/, texte)
  end

  test "`rapport` ne touche à RIEN — c'est la relecture avant le geste" do
    UserNameBackfill.rapport
    assert_equal [ nil, nil ], [ @simple.reload.first_name, @simple.last_name ]
  end
end
