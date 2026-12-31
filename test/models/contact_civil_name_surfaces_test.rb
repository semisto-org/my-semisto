require "test_helper"

# #1176 (ISC-1104) — LES SURFACES QUI SORTENT DE L'APPLICATION, GELÉES.
#
# `Contact#display_name` rend « Arnaud GIRARDIN » : c'est le défaut de
# l'interface, et il se propage tout seul dans les listes, les pickers et la
# spine. Trois familles ne doivent PAS suivre — les mailers (gelés dans
# `academy_mailer_test` et `conceptio_quote_wave_test`), le portail My Semisto et
# le contrat de l'API privée, plus les pièces comptables où le nom est une
# DONNÉE écrite en base et non un rendu.
#
# Sans ces tests, la prochaine main qui touche `display_name` referait la fuite
# en silence — c'est la leçon de #1063 (ISC-968), et elle vaut deux fois ici,
# parce que la casse ne fait pas planter : elle crie, simplement.
class ContactCivilNameSurfacesTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = @hub.users.first
    @contact = @hub.contacts.create!(kind: "person", first_name: "Arnaud", last_name: "Girardin",
                                     email: "arnaud.girardin@example.org")
  end

  # ── Portail My Semisto ───────────────────────────────────────────────────

  test "ISC-1104 — le trombinoscope My Semisto nomme en casse civile" do
    person = MySemisto::ActivityParticipants.to_person(@contact)

    assert_equal "Arnaud Girardin", person.name
    assert_no_match(/GIRARDIN/, person.name)
  end

  test "ISC-1104 — le covoiturage My Semisto ne montre que le prénom" do
    without_first_name = @hub.contacts.create!(kind: "person", last_name: "Girardin")

    assert_equal "Girardin", MySemisto::CarpoolingParticipants.anon_first_name(without_first_name),
                 "le repli passe par le nom civil, jamais par les capitales d'écran"
  end

  # ── Contrat de l'API privée ──────────────────────────────────────────────

  test "ISC-1104 — l'API sérialise le porteur d'un projet en casse civile" do
    project = Project.create!(hub: @hub, name: "Jardin-forêt des Griants", kind: "design", creator: @user)
    ProjectHolder.create!(project: project, contact: @contact, primary: true)

    holders = ProjectResource.holders(project.reload)

    assert_equal "Arnaud Girardin", holders.first[:name],
                 "le champ `name` de l'API reste le nom complet civil (#1063, ISC-968 c)"
  end

  # ── Pièces comptables : le nom y est une DONNÉE, pas un rendu ────────────

  test "ISC-1104 — le mouvement de caisse d'une recette porte le nom civil" do
    revenue = @hub.revenues.create!(
      name: "Formation greffe", amount_excl_vat_euros: "50", vat_rate: "0",
      payment_method: "cash", status: "received", contact: @contact
    )

    assert_equal "Arnaud Girardin", revenue.reload.cash_transaction.counterpart,
                 "dans une pièce comptable le nom est une DONNÉE, pas un rendu d'écran"
  end
end
