require "test_helper"

# Les pages du portail qui déposaient un fichier (annonce, documents d'un formateur,
# justificatifs de frais) redirigent vers React : une session du portail réserve
# maintenant son envoi direct au nom du membre (`ApiDirectUpload`, `MEMBER_PURPOSES`),
# voir `api_direct_uploads_member_test.rb`. Ce que ce banc gèle :
#   · la page renvoie vers son écran, avec `?kind=` d'une annonce neuve emporté ;
#   · `?ancienne=1` garde la page v1 servie (les bancs qui la lisent) ;
#   · la garde passe AVANT la redirection : une annonce d'un autre membre, une activité qu'on
#     n'anime pas (même d'un autre hub), une session d'Experience qui n'est pas la sienne
#     restent des 404 ;
#   · la prise d'identité suit la même redirection (interface unique, 2026-12-16).
# Personnes fictives. La famille, la table et l'hôte dédié : `portal_redirects_test.rb`.
class PortalRedirectsUploadsTest < ActionDispatch::IntegrationTest
  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    @creator = users(:one)
    @member = Member.create!(email: "camille.depots@exemple.org", name: "Camille Depots", locale: "fr", portal_enabled: true)
    MemberEnrollment.create!(member: @member, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def enter(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
    assert cookies[:my_semisto_session].present?
  end

  def announcement(member)
    MemberEnrollment.find_or_create_by!(member: member, hub: @hub) { |e| e.status = "active"; e.structure = structures(:semisto_asbl) }
    MarketplaceListing.create!(hub: @hub, member: member, kind: "product", title: "Figuier greffé", price_semos: "1", donation_euros: "20",
                               unit: "le figuier", stock: 5, location_kind: "pickup", location: "Beauvechain", forest_garden_pledge: true)
  end

  # Un formateur « portail seul » : sa fiche membre est liée par son contact, aucun `User`.
  def activity_he_trains(hub: @hub, name: "Taille douce")
    activity = Project.create!(hub: hub, name: name, kind: "academy", creator: @creator, academy_status: "confirmed")
    contact = Contact.create!(hub: hub, kind: "person", first_name: "Camille", last_name: "Depots", email: @member.email, member: @member)
    activity.update!(facilitator_ids: [ contact.id ])
    activity
  end

  test "le formulaire d'annonce : neuf et modifier renvoient vers l'écran ; l'annonce d'un autre membre reste un 404" do
    enter
    mine = announcement(@member)
    other = announcement(members(:two_member))

    get "/my/marketplace/new"
    assert_redirected_to "/app/marketplace/new"
    get "/my/marketplace/new", params: { kind: "rental", inconnu: "1" }
    assert_redirected_to "/app/marketplace/new?kind=rental"
    get "/my/marketplace/new", params: { ancienne: 1 }
    assert_response :success
    assert_select "[data-testid=marketplace-form]"

    get "/my/marketplace/#{mine.id}/edit"
    assert_redirected_to "/app/marketplace/#{mine.id}/edit"
    get "/my/marketplace/#{mine.id}/edit", params: { ancienne: 1 }
    assert_response :success
    assert_select "[data-testid=marketplace-form]"
    get "/my/marketplace/#{other.id}/edit"
    assert_response :not_found
    get "/my/marketplace/#{other.id}/edit", params: { ancienne: 1 }
    assert_response :not_found
  end

  test "la page d'activité du formateur : redirigée pour le formateur, 404 pour une activité qu'il n'anime pas, même d'un autre hub" do
    enter
    mine = activity_he_trains
    not_own = Project.create!(hub: @hub, name: "Pas la sienne", kind: "academy", creator: @creator, academy_status: "confirmed")
    elsewhere = Project.create!(hub: @other_hub, name: "Activité du Pays catalan", kind: "academy", creator: @creator, academy_status: "confirmed")

    get "/my/trainer/#{mine.id}"
    assert_redirected_to "/app/member/trainer/#{mine.id}"
    get "/my/trainer/#{mine.id}", params: { ancienne: 1 }
    assert_response :success
    assert_select "[data-testid=trainer-activity-header]"
    [ not_own, elsewhere ].each do |activity|
      get "/my/trainer/#{activity.id}"
      assert_response :not_found, activity.name
    end
    get "/my/trainer/0"
    assert_response :not_found
  end

  test "les justificatifs de frais d'Experience : redirigés pour le formateur de la session, 404 pour un autre membre" do
    travel_to Time.zone.local(2026, 9, 1, 10) do
      type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
      slot = @hub.experience_slots.create!(training_type: type, date: Date.new(2026, 10, 20), start_time: "09:30", end_time: "15:30",
                                              proposals_deadline: Date.new(2026, 10, 1))
      contact = @hub.contacts.create!(kind: "person", first_name: "Camille", last_name: "Depots", email: @member.email, member: @member)
      trainer = ExperienceTrainer.for_contact!(hub: @hub, contact: contact)
      agreement = @hub.experience_agreements.create!(body: "Art.")
      proposal = @hub.experience_proposals.new(experience_slot: slot, experience_trainer: trainer, title: "Greffer ses fruitiers",
                                                  summary: "Une journée.", min_participants: 3, max_participants: 12, price_euros: "60",
                                                  billing_name: "Camille", billing_number: "BE01",
                                                  planned_costs: [ { label: "Porte-greffes", amount_euros: "40" } ])
      proposal.accept_agreement!(agreement)
      proposal.save!
      @activity = proposal.select!(by: @creator)
    end

    enter
    get "/my/experience/#{@activity.id}/expenses"
    assert_redirected_to "/app/member/experience/#{@activity.id}/expenses"
    get "/my/experience/#{@activity.id}/expenses", params: { ancienne: 1 }
    assert_response :success
    assert_select "[data-testid=experience-expense-form]"

    other = Member.create!(email: "lea.depots@exemple.org", name: "Léa Depots", locale: "fr", portal_enabled: true)
    MemberEnrollment.create!(member: other, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    enter(other)
    get "/my/experience/#{@activity.id}/expenses"
    assert_response :not_found
  end

  # Un formateur qui a aussi l'accès My Semisto à l'activité, sans y être inscrit : `rights.can_upload?`,
  # donc le dépôt de documents (la v1 le gardait sur sa page, l'écran React le porte par `training_document`).
  def draggable_activity(hub: @hub, name: "Greffe de printemps")
    activity = activity_he_trains(hub: hub, name: name)
    contact = Contact.find_by!(hub: hub, member: @member)
    activity.update!(access_contact_ids: [ contact.id ])
    assert MySemisto::ActivityRights.for(@member, activity).can_upload?
    activity
  end

  def make_designer!
    NotebookTeamMember.assign!(@hub, :designer, [ @member.id ])
  end

  test "la fiche d'une activité d'un formateur qui peut déposer renvoie vers l'écran (DepotDocuments) ; une activité d'un autre hub reste un 404" do
    enter
    fileable = draggable_activity
    elsewhere = Project.create!(hub: @other_hub, name: "Activité du Pays catalan", kind: "academy", creator: @creator, academy_status: "confirmed")

    get "/my/academy/#{fileable.id}"
    assert_redirected_to "/app/member/activities/#{fileable.id}"
    get "/my/academy/#{fileable.id}", params: { ancienne: 1 }
    assert_response :success
    get "/my/academy/#{elsewhere.id}"
    assert_response :not_found
    get "/my/academy/#{elsewhere.id}", params: { ancienne: 1 }
    assert_response :not_found
  end

  test "l'atelier des carnets : renvoie vers l'écran pour le graphiste (Publier y dépose le PDF), le refus reste le refus pour qui n'est pas de l'équipe" do
    enter
    get "/my/notebooks/workshop"
    assert_redirected_to "/my/notebooks", "hors équipe : la garde passe avant la redirection"

    make_designer!
    get "/my/notebooks/workshop"
    assert_redirected_to "/app/member/notebooks/workshop"
    get "/my/notebooks/workshop", params: { ancienne: 1 }
    assert_response :success
    assert_select "h1", text: I18n.t("carnets.workshop.title")
  end

  test "la prise d'identité renvoie aussi carnets, atelier, fiche déposante et marketplace filtrée vers l'app" do
    activity = draggable_activity
    make_designer!
    sign_in_as @creator
    get "/my/auth/verify", params: { token: MySemisto::Token.generate_impersonation_token(@member) }
    assert cookies[:my_semisto_impersonation].present?
    [ "/my/notebooks", "/my/notebooks/workshop", "/my/academy/#{activity.id}", "/my/marketplace?pay=donation&validated=1" ].each do |path|
      get path
      assert_response :redirect, path
      assert_match %r{\Ahttp://www\.example\.com/app/}, response.location, path
    end
  end

  test "la prise d'identité renvoie aussi annonce et espace formateur vers l'app" do
    mine = announcement(@member)
    activity = activity_he_trains
    sign_in_as @creator
    get "/my/auth/verify", params: { token: MySemisto::Token.generate_impersonation_token(@member) }
    assert cookies[:my_semisto_impersonation].present?
    get "/my/marketplace/#{mine.id}/edit"
    assert_redirected_to "/app/marketplace/#{mine.id}/edit"
    get "/my/trainer/#{activity.id}"
    assert_redirected_to "/app/member/trainer/#{activity.id}"
  end
end
