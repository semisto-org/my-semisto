require "test_helper"

# Les pages du portail qui déposaient un fichier (annonce, documents d'un formateur,
# justificatifs de frais) redirigent vers React : une session du portail réserve
# maintenant son envoi direct au nom du membre (`ApiDirectUpload`, `MEMBER_PURPOSES`),
# voir `api_direct_uploads_membre_test.rb`. Ce que ce banc gèle :
#   · la page renvoie vers son écran, avec `?kind=` d'une annonce neuve emporté ;
#   · `?ancienne=1` garde la page v1 servie (les bancs qui la lisent) ;
#   · la garde passe AVANT la redirection : une annonce d'un autre membre, une activité qu'on
#     n'anime pas (même d'un autre hub), une session d'Experience qui n'est pas la sienne
#     restent des 404 ;
#   · la prise d'identité suit la même redirection (interface unique, 2026-12-16).
# Personnes fictives. La famille, la table et l'hôte dédié : `redirections_portail_test.rb`.
class RedirectionsPortailDepotsTest < ActionDispatch::IntegrationTest
  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    @createur = users(:one)
    @membre = Member.create!(email: "camille.depots@exemple.org", name: "Camille Depots", locale: "fr", portal_enabled: true)
    MemberEnrollment.create!(member: @membre, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def entrer(membre = @membre)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(membre) }
    assert cookies[:my_semisto_session].present?
  end

  def annonce(membre)
    MemberEnrollment.find_or_create_by!(member: membre, hub: @hub) { |e| e.status = "active"; e.structure = structures(:semisto_asbl) }
    MarketplaceListing.create!(hub: @hub, member: membre, kind: "product", title: "Figuier greffé", price_semos: "1", donation_euros: "20",
                               unit: "le figuier", stock: 5, location_kind: "pickup", location: "Beauvechain", forest_garden_pledge: true)
  end

  # Un formateur « portail seul » : sa fiche membre est liée par son contact, aucun `User`.
  def activite_dont_il_forme(hub: @hub, nom: "Taille douce")
    activite = Project.create!(hub: hub, name: nom, kind: "academy", creator: @createur, academy_status: "confirmed")
    contact = Contact.create!(hub: hub, kind: "person", first_name: "Camille", last_name: "Depots", email: @membre.email, member: @membre)
    activite.update!(facilitator_ids: [ contact.id ])
    activite
  end

  test "le formulaire d'annonce : neuf et modifier renvoient vers l'écran ; l'annonce d'un autre membre reste un 404" do
    entrer
    mienne = annonce(@membre)
    autre = annonce(members(:two_member))

    get "/my/marketplace/new"
    assert_redirected_to "/app/marketplace/new"
    get "/my/marketplace/new", params: { kind: "rental", inconnu: "1" }
    assert_redirected_to "/app/marketplace/new?kind=rental"
    get "/my/marketplace/new", params: { ancienne: 1 }
    assert_response :success
    assert_select "[data-testid=marketplace-form]"

    get "/my/marketplace/#{mienne.id}/edit"
    assert_redirected_to "/app/marketplace/#{mienne.id}/edit"
    get "/my/marketplace/#{mienne.id}/edit", params: { ancienne: 1 }
    assert_response :success
    assert_select "[data-testid=marketplace-form]"
    get "/my/marketplace/#{autre.id}/edit"
    assert_response :not_found
    get "/my/marketplace/#{autre.id}/edit", params: { ancienne: 1 }
    assert_response :not_found
  end

  test "la page d'activité du formateur : redirigée pour le formateur, 404 pour une activité qu'il n'anime pas, même d'un autre hub" do
    entrer
    mienne = activite_dont_il_forme
    pas_la_sienne = Project.create!(hub: @hub, name: "Pas la sienne", kind: "academy", creator: @createur, academy_status: "confirmed")
    ailleurs = Project.create!(hub: @autre_hub, name: "Activité du Pays catalan", kind: "academy", creator: @createur, academy_status: "confirmed")

    get "/my/trainer/#{mienne.id}"
    assert_redirected_to "/app/member/trainer/#{mienne.id}"
    get "/my/trainer/#{mienne.id}", params: { ancienne: 1 }
    assert_response :success
    assert_select "[data-testid=trainer-activity-header]"
    [ pas_la_sienne, ailleurs ].each do |activite|
      get "/my/trainer/#{activite.id}"
      assert_response :not_found, activite.name
    end
    get "/my/trainer/0"
    assert_response :not_found
  end

  test "les justificatifs de frais d'Experience : redirigés pour le formateur de la session, 404 pour un autre membre" do
    travel_to Time.zone.local(2026, 9, 1, 10) do
      type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
      creneau = @hub.experience_slots.create!(training_type: type, date: Date.new(2026, 10, 20), start_time: "09:30", end_time: "15:30",
                                              proposals_deadline: Date.new(2026, 10, 1))
      contact = @hub.contacts.create!(kind: "person", first_name: "Camille", last_name: "Depots", email: @membre.email, member: @membre)
      formateur = ExperienceTrainer.for_contact!(hub: @hub, contact: contact)
      accord = @hub.experience_agreements.create!(body: "Art.")
      proposition = @hub.experience_proposals.new(experience_slot: creneau, experience_trainer: formateur, title: "Greffer ses fruitiers",
                                                  summary: "Une journée.", min_participants: 3, max_participants: 12, price_euros: "60",
                                                  billing_name: "Camille", billing_number: "BE01",
                                                  planned_costs: [ { label: "Porte-greffes", amount_euros: "40" } ])
      proposition.accept_agreement!(accord)
      proposition.save!
      @activite = proposition.select!(by: @createur)
    end

    entrer
    get "/my/experience/#{@activite.id}/expenses"
    assert_redirected_to "/app/member/experience/#{@activite.id}/expenses"
    get "/my/experience/#{@activite.id}/expenses", params: { ancienne: 1 }
    assert_response :success
    assert_select "[data-testid=experience-expense-form]"

    autre = Member.create!(email: "lea.depots@exemple.org", name: "Léa Depots", locale: "fr", portal_enabled: true)
    MemberEnrollment.create!(member: autre, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    entrer(autre)
    get "/my/experience/#{@activite.id}/expenses"
    assert_response :not_found
  end

  # Un formateur qui a aussi l'accès My Semisto à l'activité, sans y être inscrit : `rights.can_upload?`,
  # donc le dépôt de documents (la v1 le gardait sur sa page, l'écran React le porte par `training_document`).
  def activite_deposable(hub: @hub, nom: "Greffe de printemps")
    activite = activite_dont_il_forme(hub: hub, nom: nom)
    contact = Contact.find_by!(hub: hub, member: @membre)
    activite.update!(access_contact_ids: [ contact.id ])
    assert MySemisto::ActivityRights.for(@membre, activite).can_upload?
    activite
  end

  def graphiste!
    CarnetTeamMember.assign!(@hub, :designer, [ @membre.id ])
  end

  test "la fiche d'une activité d'un formateur qui peut déposer renvoie vers l'écran (DepotDocuments) ; une activité d'un autre hub reste un 404" do
    entrer
    deposable = activite_deposable
    ailleurs = Project.create!(hub: @autre_hub, name: "Activité du Pays catalan", kind: "academy", creator: @createur, academy_status: "confirmed")

    get "/my/academy/#{deposable.id}"
    assert_redirected_to "/app/member/activities/#{deposable.id}"
    get "/my/academy/#{deposable.id}", params: { ancienne: 1 }
    assert_response :success
    get "/my/academy/#{ailleurs.id}"
    assert_response :not_found
    get "/my/academy/#{ailleurs.id}", params: { ancienne: 1 }
    assert_response :not_found
  end

  test "l'atelier des carnets : renvoie vers l'écran pour le graphiste (Publier y dépose le PDF), le refus reste le refus pour qui n'est pas de l'équipe" do
    entrer
    get "/my/notebooks/workshop"
    assert_redirected_to "/my/notebooks", "hors équipe : la garde passe avant la redirection"

    graphiste!
    get "/my/notebooks/workshop"
    assert_redirected_to "/app/member/notebooks/workshop"
    get "/my/notebooks/workshop", params: { ancienne: 1 }
    assert_response :success
    assert_select "h1", text: I18n.t("carnets.workshop.title")
  end

  test "la prise d'identité renvoie aussi carnets, atelier, fiche déposante et marketplace filtrée vers l'app" do
    activite = activite_deposable
    graphiste!
    sign_in_as @createur
    get "/my/auth/verify", params: { token: MySemisto::Token.generate_impersonation_token(@membre) }
    assert cookies[:my_semisto_impersonation].present?
    [ "/my/notebooks", "/my/notebooks/workshop", "/my/academy/#{activite.id}", "/my/marketplace?pay=donation&validated=1" ].each do |chemin|
      get chemin
      assert_response :redirect, chemin
      assert_match %r{\Ahttp://www\.example\.com/app/}, response.location, chemin
    end
  end

  test "la prise d'identité renvoie aussi annonce et espace formateur vers l'app" do
    mienne = annonce(@membre)
    activite = activite_dont_il_forme
    sign_in_as @createur
    get "/my/auth/verify", params: { token: MySemisto::Token.generate_impersonation_token(@membre) }
    assert cookies[:my_semisto_impersonation].present?
    get "/my/marketplace/#{mienne.id}/edit"
    assert_redirected_to "/app/marketplace/#{mienne.id}/edit"
    get "/my/trainer/#{activite.id}"
    assert_redirected_to "/app/member/trainer/#{activite.id}"
  end
end
