require "test_helper"

# #1063 (ISC-965 / ISC-967 / ISC-969) — LE NOM D'UN UTILISATEUR, MESURÉ.
#
# Trois méthodes, trois rôles, et une cascade de replis qui ne doit JAMAIS
# rendre une chaîne vide ni un espace orphelin :
#
#   composed_name  « Prénom Nom » brut, `nil` si les deux moitiés manquent
#   full_name      « Prénom Nom », repli e-mail — les trois exceptions
#   display_name   le prénom, repli nom complet puis e-mail — l'interface
#
# Le découpage de la reprise est testé ici aussi, parce que c'est LUI que le
# writer `full_name=` réutilise : deux règles de découpage auraient divergé au
# premier nom composé.
class UserNameTest < ActiveSupport::TestCase
  def account(first_name:, name: nil, email: "essai-#{SecureRandom.hex(4)}@terranova.test")
    User.create!(email_address: email, first_name: first_name, last_name: name, password: "password-1063")
  end

  # ── Découpage ──────────────────────────────────────────────────────────────

  test "le découpage se fait au PREMIER espace, le reste part dans le nom" do
    assert_equal [ "Michael", "Brasseur" ], UserNameBackfill.split("Michael Brasseur")
    assert_equal [ "Marie-Claire", "Van den Berg" ], UserNameBackfill.split("Marie-Claire Van den Berg")
  end

  test "un nom SANS espace donne un prénom seul et un nom vide" do
    assert_equal [ "Nova", nil ], UserNameBackfill.split("Nova")
  end

  test "un nom absent ou blanc ne fabrique aucune moitié" do
    assert_equal [ nil, nil ], UserNameBackfill.split(nil)
    assert_equal [ nil, nil ], UserNameBackfill.split("   ")
  end

  test "les espaces superflus ne créent pas de moitié vide" do
    assert_equal [ "Michael", "Brasseur" ], UserNameBackfill.split("  Michael   Brasseur  ")
  end

  # ── Les trois méthodes et leurs replis ─────────────────────────────────────

  test "display_name rend le PRÉNOM, full_name le nom complet" do
    u = account(first_name: "Michael", name: "Brasseur")
    assert_equal "Michael", u.display_name
    assert_equal "Michael Brasseur", u.full_name
    assert_equal "Michael Brasseur", u.composed_name
  end

  test "sans prénom, display_name descend sur le nom complet — jamais de vide" do
    u = account(first_name: nil, name: "Brasseur")
    assert_equal "Brasseur", u.display_name
    assert_equal "Brasseur", u.full_name
    refute_includes u.full_name, "  ", "un espace orphelin trahit une moitié manquante"
  end

  test "sans prénom NI nom, les deux descendent sur l'adresse e-mail" do
    u = account(first_name: nil, name: nil, email: "sans-nom@terranova.test")
    assert_equal "sans-nom@terranova.test", u.display_name
    assert_equal "sans-nom@terranova.test", u.full_name
    assert_nil u.composed_name, "le nom composé BRUT ne se replie pas sur l'e-mail"
  end

  test "aucune des deux méthodes ne rend jamais une chaîne vide" do
    [ [ "Michael", "Brasseur" ], [ "Nova", nil ], [ nil, "Brasseur" ], [ nil, nil ], [ "  ", "  " ] ].each do |first_name, name|
      u = account(first_name: first_name, name: name)
      refute_predicate u.display_name.to_s.strip, :empty?, "display_name vide pour #{[ first_name, name ].inspect}"
      refute_predicate u.full_name.to_s.strip, :empty?, "full_name vide pour #{[ first_name, name ].inspect}"
    end
  end

  test "full_name= écrit les deux moitiés d'un seul nom complet" do
    u = account(first_name: "X")
    u.update!(full_name: "Marie-Claire Van den Berg")
    assert_equal [ "Marie-Claire", "Van den Berg" ], [ u.reload.first_name, u.last_name ]
  end

  # ── Nova : le cas limite qui casse un découpage naïf ───────────────────────

  test "Nova s'appelle Nova partout — prénom, nom complet, initiales" do
    nova = User.nova
    assert_equal "Nova", nova.display_name
    assert_equal "Nova", nova.full_name
    assert_equal "NO", ApplicationController.helpers.avatar_initial(nova)
  end

  # ── La colonne `name` est morte, mais elle est encore là ───────────────────

  test "plus personne ne peut lire ni écrire users.name par le modèle" do
    assert_raises(NoMethodError) { users(:one).name }
    assert_raises(ActiveModel::UnknownAttributeError) { users(:one).update!(name: "Contournement") }
  end

  test "la colonne existe TOUJOURS en base — c'est ce qui rend le retour arrière trivial" do
    columns = ActiveRecord::Base.connection.columns("users").map(&:name)
    assert_includes columns, "name"
    assert_includes columns, "first_name"
    assert_includes columns, "last_name"
  end

  # ── ISC-967 — les initiales restent celles du NOM COMPLET ─────────────────

  test "la pastille porte DEUX initiales, tirées du nom complet" do
    u = account(first_name: "Michael", name: "Brasseur")
    assert_equal "MB", ApplicationController.helpers.avatar_initial(u),
                 "calculées sur le prénom, elles diraient « MI » — deux lettres qui ne désignent personne"
  end

  test "un objet sans full_name (Contact, Chatbot) garde ses initiales d'avant" do
    contact = Contact.new(kind: "person", first_name: "Léa", last_name: "Martin", email: "lea@example.com")
    assert_equal "LM", ApplicationController.helpers.avatar_initial(contact)
  end

  # ── ISC-969 — Member ne bouge pas ──────────────────────────────────────────

  test "le Member provisionné reçoit le NOM COMPLET, pas le prénom" do
    u = account(first_name: "Michael", name: "Brasseur", email: "member-1063@terranova.test")
    assert_equal "Michael Brasseur", u.member.name
  end

  test "un utilisateur sans nom laisse le Member sans nom — jamais une adresse e-mail" do
    u = account(first_name: nil, name: nil, email: "anonyme-1063@terranova.test")
    assert_nil u.member.name
  end

  test "promouvoir un Member en User découpe son nom unique" do
    member = Member.create!(email: "promu-1063@terranova.test", name: "Anne Lemercier", locale: "fr")
    user = member.promote_to_user!(password: "password-1063")
    assert_equal [ "Anne", "Lemercier" ], [ user.first_name, user.last_name ]
    assert_equal "Anne Lemercier", member.reload.name, "le champ unique du Member ne se scinde pas"
  end

  # ── L'ordre des listes de personnes, INCHANGÉ ─────────────────────────────

  test "par_nom trie comme le nom complet le faisait, sur les colonnes vivantes" do
    hub = hubs(:wallonie)
    zoe  = account(first_name: "Zoé", name: "Abbé", email: "zoe-1063@terranova.test")
    anne = account(first_name: "Anne", name: "Dewalle", email: "anne-1063@terranova.test")
    [ zoe, anne ].each { |u| hub.memberships.create!(user: u, role: "member") }

    order = hub.users.by_name.to_a
    assert_operator order.index(anne), :<, order.index(zoe),
                    "l'ordre est celui du NOM COMPLET (donc du prénom d'abord), pas du nom de famille"
  end

  test "une personne créée APRÈS la reprise se range à sa place alphabétique" do
    hub = hubs(:wallonie)
    # C'est le défaut que `order(:name)` aurait laissé passer en silence : la
    # colonne gelée est NULL pour tout compte neuf, qui s'empilait donc en fin
    # de liste dans l'ordre des identifiants.
    middle = account(first_name: "Mohammad", name: "Weberling", email: "mohammad-1063@terranova.test")
    zoe    = account(first_name: "Zoé", name: "Abbé", email: "zoe2-1063@terranova.test")
    [ zoe, middle ].each { |u| hub.memberships.create!(user: u, role: "member") }

    order = hub.users.by_name.to_a
    assert_operator order.index(middle), :<, order.index(zoe)
  end

  test "la recherche de personnes trouve par prénom, par nom et par nom complet" do
    hub = hubs(:wallonie)
    target = account(first_name: "Marie-Claire", name: "Van den Berg", email: "mc-1063@terranova.test")
    hub.memberships.create!(user: target, role: "member")

    [ "%marie%", "%van den berg%", "%Marie-Claire Van den Berg%", "%mc-1063%" ].each do |reason|
      assert_includes hub.users.name_or_email_like(reason).to_a, target, "motif #{reason}"
    end
  end

  test "un compte sans nom de famille reste trouvable — pas d'espace orphelin en SQL" do
    hub = hubs(:wallonie)
    nova = User.nova
    hub.memberships.find_or_create_by!(user: nova) { |m| m.role = "member" }
    assert_includes hub.users.name_or_email_like("%nova%").to_a, nova
  end
end
