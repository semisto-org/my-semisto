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
  def set_former_name!(user, name)
    ActiveRecord::Base.connection.update(
      ActiveRecord::Base.sanitize_sql_array(
        [ "UPDATE users SET name = ?, first_name = NULL, last_name = NULL WHERE id = ?", name, user.id ]
      )
    )
  end

  def account!(email, former_name)
    user = User.create!(email_address: email, password: "password-1063")
    set_former_name!(user, former_name)
    user
  end

  setup do
    # Les quatre cas que la stratégie de test de l'issue nomme.
    @simple   = account!("simple-1063@terranova.test", "Michael Brasseur")
    @compose  = account!("compose-1063@terranova.test", "Marie-Claire Van den Berg")
    @without_space = account!("nova-1063@terranova.test", "Nova")
    @without_name = account!("vide-1063@terranova.test", nil)
    @mine = [ @simple, @compose, @without_space, @without_name ]
  end

  def my_rows(report) = report.select { |l| @mine.map(&:id).map(&:to_s).include?(l.id.to_s) }

  test "les quatre formes de nom se reprennent correctement" do
    UserNameBackfill.perform!

    assert_equal [ "Michael", "Brasseur" ], [ @simple.reload.first_name, @simple.last_name ]
    assert_equal [ "Marie-Claire", "Van den Berg" ], [ @compose.reload.first_name, @compose.last_name ]
    assert_equal [ "Nova", nil ], [ @without_space.reload.first_name, @without_space.last_name ]
    assert_equal [ nil, nil ], [ @without_name.reload.first_name, @without_name.last_name ]
  end

  test "Nova garde son nom : prénom seul, nom vide, et « Nova » à l'écran" do
    UserNameBackfill.perform!
    assert_equal "Nova", @without_space.reload.display_name
    assert_equal "Nova", @without_space.full_name
  end

  test "un compte sans nom ne se replie pas sur une chaîne vide" do
    UserNameBackfill.perform!
    assert_equal "vide-1063@terranova.test", @without_name.reload.display_name
    assert_nil @without_name.composed_name
  end

  test "la reprise est IDEMPOTENTE : la rejouer ne change rien" do
    UserNameBackfill.perform!
    before = @mine.map { |u| [ u.reload.first_name, u.last_name ] }

    UserNameBackfill.perform!
    assert_equal before, @mine.map { |u| [ u.reload.first_name, u.last_name ] }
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
    report = my_rows(UserNameBackfill.report)

    michael = report.find { |l| l.email == @simple.email_address }
    assert_equal [ "Michael Brasseur", "Michael", "Brasseur", "repris" ],
                 [ michael.former, michael.first_name, michael.name, michael.state ]

    empty = report.find { |l| l.email == @without_name.email_address }
    assert_equal "sans nom (rien à reprendre)", empty.state
  end

  test "le rapport signale ce qui est déjà posé plutôt que de le reprendre" do
    UserNameBackfill.perform!
    report = my_rows(UserNameBackfill.report)
    assert_equal [ "déjà posé (intact)" ], report.map(&:state).uniq - [ "sans nom (rien à reprendre)" ]
  end

  test "le rapport se rend en texte, une ligne par compte" do
    text = UserNameBackfill.to_text(my_rows(UserNameBackfill.report))
    assert_equal 4, text.lines.size
    assert_match(/Michael Brasseur\s+→ Michael\s+\/ Brasseur/, text)
    assert_match(/Nova\s+→ Nova\s+\/ ∅/, text)
    assert_match(/∅\s+→ ∅\s+\/ ∅/, text)
  end

  test "`rapport` ne touche à RIEN — c'est la relecture avant le geste" do
    UserNameBackfill.report
    assert_equal [ nil, nil ], [ @simple.reload.first_name, @simple.last_name ]
  end
end
