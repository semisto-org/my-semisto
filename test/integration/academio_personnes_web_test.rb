require "test_helper"

# Refonte, étape 6 (2026-10-16) — la rubrique « Personnes » d'Academy :
# participant·es (avec retours et solde dû), formateur·rices, lieux, et
# l'historique de chacun sur sa fiche (Academio::PeopleHistory).
class AcademioPersonnesWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    @lieu = @hub.training_locations.create!(name: "Ferme d'Ahinvaux")
    @christophe = @hub.contacts.create!(kind: "person", first_name: "Christophe", last_name: "Taille")
    @lea = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin", email: "lea@example.com")

    @focus = session!("Focus jardin-forêt", starts_on: 20.days.from_now.to_date)
    @ancienne = session!("Taille d'hiver", starts_on: 200.days.ago.to_date)
    @ancienne.update!(status: "archived")

    # Léa : inscrite à Focus (90 € dus, 30 payés), ancienne participante avec un retour.
    focus_list = @focus.training_root
    adulte = Recording.compose!(bucket: @focus, creator: @user, parent: focus_list,
                                recordable: ParticipantCategory.new(label: "Adulte", price_cents: 9000)).recordable
    inscription = Recording.compose!(bucket: @focus, creator: @user, parent: focus_list,
                                     recordable: Participant.new(contact: @lea, participant_category: adulte, status: "registered", source: "manual"),
                                     title: @lea.display_name).recordable
    inscription.payments.create!(amount_cents: 3000, status: "paid", kind: "deposit")
    @inscription = inscription
    Recording.compose!(bucket: @ancienne, creator: @user, parent: @ancienne.training_root,
                       recordable: Participant.new(contact: @lea, status: "confirmed", source: "manual"), title: @lea.display_name)
    schedule = @ancienne.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    seance = Recording.compose!(bucket: @ancienne, creator: @user, parent: schedule,
                                recordable: ScheduleEntry.new(starts_at: 200.days.ago), title: "Jour 1")
    Recording.compose!(bucket: @ancienne, creator: @user, parent: seance,
                       recordable: SessionFeedback.new(schedule_entry: seance.recordable, rating: 5, contact: @lea), title: "Retour")
  end

  test "l'onglet Annuaire ouvre les participant·es, avec retours et solde dû" do
    get academio_participants_path
    assert_response :success
    assert_select "[data-testid=academio-tab-contacts][aria-current=page]", text: /Annuaire/
    assert_select "[data-testid=academio-subtab-participants][aria-current=page]"
    row = css_select("[data-testid=academio-participant-row]").find { |tr| tr.text.include?("Léa") }
    assert_equal "1", row.at_css("[data-testid=participant-feedbacks]").text.strip
    assert_match(/60,00/, row.at_css("[data-testid=participant-due]").text)
  end

  # 2026-10-21 — le cursus 2026-2027 annulé, acomptes remboursés : ses inscrit·es
  # « devaient » encore le prix plein dans Personnes. Une session annulée n'attend rien.
  test "une session annulée ne laisse aucun solde dû" do
    @focus.update!(academy_status: "cancelled")

    get academio_participants_path
    row = css_select("[data-testid=academio-participant-row]").find { |tr| tr.text.include?("Léa") }
    assert_no_match(/60,00/, row.at_css("[data-testid=participant-due]").text)

    get academio_contact_path(@lea)
    assert_select "[data-testid=history-due]", 0
  end

  test "les formateur·rices : prochaine session et sessions animées" do
    @focus.update!(facilitator_ids: [ @christophe.id ])
    @ancienne.update!(facilitator_ids: [ @christophe.id ])

    get academio_facilitators_path
    assert_response :success
    assert_select "[data-testid=academio-subtab-facilitators][aria-current=page]"
    assert_select "[data-testid=academio-facilitator-row]", 1
    assert_select "[data-testid=facilitator-next]", text: /Focus jardin-forêt/
    assert_select "[data-testid=facilitator-led]", text: /1 à venir · 1 passée/
  end

  test "les lieux : sessions à venir et passées" do
    get academio_venues_path
    assert_response :success
    assert_select "[data-testid=academio-venue-row]", 1
    assert_select "[data-testid=venue-next]", text: /Focus jardin-forêt/
    assert_select "[data-testid=venue-sessions]", text: /1 à venir · 1 passée/
  end

  # 2026-10-28 (Michael) — « comment j'ajoute des personnes à l'annuaire de
  # formateurs ? » : un bouton, qui crée le contact étiqueté « formateur·rice ».
  test "Ajouter un·e formateur·rice crée un contact qui apparaît tout de suite dans la liste" do
    get academio_facilitators_path
    assert_select "a[data-testid=academio-new-facilitator][href=?]", new_academio_contact_path(role: "facilitator")

    get new_academio_contact_path(role: "facilitator")
    assert_response :success
    assert_select "h1", text: "Ajouter un·e formateur·rice"
    assert_select "input#contact_tag_list[value=?]", "academy, formateur·rice"

    post academio_contacts_path, params: { contact: { kind: "person", first_name: "Nora", last_name: "Saule", tag_list: "academy, formateur·rice" } }
    nora = @hub.contacts.find_by!(first_name: "Nora")
    assert_equal %w[academy formateur·rice], nora.tags.map(&:name).sort

    get academio_facilitators_path
    assert_select "[data-testid=academio-facilitator-row]", text: /Nora/
  end

  test "Ajouter un lieu, depuis Annuaire › Lieux, ouvre le formulaire de Réglages › Lieux" do
    get academio_venues_path
    assert_select "a[data-testid=academio-new-venue][href=?]", academio_locations_path(new: 1)

    get academio_locations_path(new: 1)
    assert_select "#academio-locations-new[data-disclosure-open-value=true]"
    get academio_locations_path
    assert_select "#academio-locations-new[data-disclosure-open-value=false]"
  end

  test "la fiche d'une personne porte son historique Academy" do
    get academio_contact_path(@lea)
    assert_response :success
    assert_select "[data-testid=academio-person-history] [data-testid=history-participation]", 2
    assert_select "[data-testid=history-participation]", text: /Taille d'hiver.*1 retour/m
    assert_select "[data-testid=history-due]", text: /60,00/
    # 2026-10-28 — le retour est le fil d'Ariane : Academy › Annuaire.
    assert_select "[data-testid=contact-back]", count: 0
    assert_select "[data-testid=perma-crumbs] a[href=?]", academio_participants_path, text: "Annuaire"

    @focus.update!(facilitator_ids: [ @christophe.id ])
    get academio_contact_path(@christophe)
    assert_response :success
    assert_select "[data-testid=history-facilitation]", text: /Focus jardin-forêt/
  end


  # 2026-10-27 (demande de Mohammad) — la fiche de la personne montre l'échéancier
  # de chaque inscription (payé, à venir) et mène à « Encaisser », déplié.
  test "la fiche montre l'échéancier et mène à Encaisser dans la formation" do
    get academio_contact_path(@lea)
    assert_select "[data-testid=history-plan]", 0
    assert_select "[data-testid=history-plan-define]", 1

    PaymentPlan.define!(@inscription, [
      { label: "Acompte", amount_cents: 3000, due_on: Date.current - 5 },
      { amount_cents: 6000, due_on: Date.current + 30 }
    ])
    get academio_contact_path(@lea)
    chips = css_select("[data-testid=history-plan-chip]")
    assert_equal %w[paid upcoming], chips.map { |c| c["data-state"] }
    assert_match(/60,00/, chips.last.text)
    link = css_select("[data-testid=history-plan-manage]").first
    rec = Recording.find_by!(recordable: @inscription)
    # The v2 session screen opens « Encaisser » on that row (`?collect=`).
    assert_equal "/app/academy/sessions/#{rec.parent_id}?collect=#{rec.id}", link["href"]

    # The v1 row still honours the same parameter, for an old link.
    get participant_list_path(rec.parent_id, collect: rec.id)
    assert_response :success
    assert_select "#participant-#{rec.id}[data-disclosure-open-value=true]"
    assert_select "[data-testid=participant-row][data-disclosure-open-value=false]", 0
  end

  private

  def session!(name, starts_on:)
    project = Project.create!(hub: @hub, name: name, kind: "academy", creator: @user,
                              training_location: @lieu, starts_on: starts_on, ends_on: starts_on)
    project.project_memberships.create!(user: @user)
    project.participant_list_root(creator: @user)
    project
  end
end
