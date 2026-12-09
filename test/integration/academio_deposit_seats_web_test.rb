require "test_helper"

# #1077 — UNE PLACE N'EST PRISE QUE LORSQUE L'ACOMPTE EST REÇU, et les inscriptions
# qui l'attendent se disent à côté, avec leur âge. Jeu de données de « Focus sur mon
# jardin-forêt 03/2027 » : 5 inscriptions, 8 places, 3 réellement prises (Jules a
# versé son acompte, Patricia a réglé le duo, Octave est couvert par ce duo), 2 en
# attente d'acompte (Valère depuis 43 jours, Cécile depuis 3).
class AcademioDepositSeatsWebTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  PRIX = 98_000
  DUO  = 170_000
  AUJOURDHUI = Time.zone.local(2026, 9, 3, 12, 0)

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @activity = Project.create!(hub: @hub, name: "Focus sur mon jardin-forêt 03/2027", kind: "academy",
      registration_mode: "open", academy_status: "confirmed", max_participants: 8, creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list_rec = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @list = @list_rec.recordable
    @cat = Recording.compose!(bucket: @activity, creator: @user, parent: @list_rec,
      recordable: ParticipantCategory.new(label: "Participation", price_cents: PRIX, deposit_cents: 20_000, quota: 8)).recordable
    @pack = Recording.compose!(bucket: @activity, creator: @user, parent: @list_rec,
      recordable: TrainingPack.new(name: "Pack duo", price_cents: DUO)).recordable
    @pack.training_pack_items.create!(participant_category: @cat, quantity: 2)

    travel_to(AUJOURDHUI - 51.days) do
      jules = inscrire("Jules", "Hautecoeur")
      jules.payments.create!(amount_cents: 10_000, status: "paid", kind: "deposit", paid_at: Time.current)
    end
    travel_to(AUJOURDHUI - 43.days) do
      @valère = inscrire("Valère", "Svensson")
      @valère.payments.create!(amount_cents: 10_000, status: "pending", kind: "deposit")
    end
    travel_to(AUJOURDHUI - 24.days) do
      patricia = inscrire("Patricia", "Fischbach", pack_seat: true)
      patricia.registration_packs.create!(training_pack: @pack, quantity: 1)
      patricia.payments.create!(amount_cents: DUO, status: "paid", kind: "full", paid_at: Time.current)
      inscrire("Octave", "Maesens", companion_of: patricia)
    end
    travel_to(AUJOURDHUI - 3.days) do
      @cécile = inscrire("Cécile", "Wenders")
      @cécile.payments.create!(amount_cents: 20_000, status: "pending", kind: "deposit")
    end

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  teardown { travel_back }

  # L'en-tête, les pastilles « Place libérée » et la section « À traiter » sont
  # ceux de l'écran React de la session : ils sont lus dans
  # `GET /api/v1/my/academy/sessions/:id` (api_my_academy_session_test). Ici ne reste
  # que le compte des places, partagé avec le formulaire public.
  test "les places libres du formulaire : 8 moins 3 prises, les attentes de plus de 24 h ne retiennent rien" do
    travel_to(AUJOURDHUI)
    assert_equal 5, @cat.reload.spots_left, "le même chiffre que le formulaire public"
  end

  test "une réservation de moins de 24 h réduit les places libres" do
    travel_to(AUJOURDHUI)
    fraiche = inscrire("Zoé", "Pressée")
    fraiche.payments.create!(amount_cents: 20_000, status: "pending", kind: "deposit")

    assert_equal 4, @cat.reload.spots_left
  end

  test "la page v1 de la formation mène à l'écran React de la session" do
    get participant_list_path(@list_rec)
    assert_redirected_to "/app/academy/sessions/#{@list_rec.id}"
  end

  test "le Remplissage d'Academio compte les mêmes places" do
    travel_to(AUJOURDHUI)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    get academio_reporting_path
    assert_response :success

    assert_select "[data-testid=reporting-enrolled]", text: /\A3/
    assert_select "[data-testid=reporting-awaiting]", text: "+2"
  end

  # ── LE GESTE MANUEL ────────────────────────────────────────────────────────

  test "« Relancer l'acompte » envoie la relance et le dit, une seule fois par jour" do
    travel_to(AUJOURDHUI)
    valère_rec = @valère.recording

    assert_enqueued_emails 1 do
      post remind_deposit_participant_path(valère_rec)
    end
    assert_redirected_to participant_list_path(@list_rec)
    assert_equal "Relance envoyée à valere@example.com.", flash[:notice]

    # Deux fois dans l'après-midi : non.
    assert_no_enqueued_emails do
      post remind_deposit_participant_path(valère_rec)
    end
    assert_match "déjà partie aujourd'hui", flash[:alert]

    # La semaine suivante : oui — un geste manuel n'est pas un job.
    travel_to(AUJOURDHUI + 7.days)
    assert_enqueued_emails 1 do
      post remind_deposit_participant_path(valère_rec)
    end
  end

  test "relancer quelqu'un qui a payé est refusé, sans e-mail" do
    travel_to(AUJOURDHUI)
    jules = Participant.joins(:contact).find_by(contacts: { first_name: "Jules" })

    assert_no_enqueued_emails do
      post remind_deposit_participant_path(jules.recording)
    end
    assert_match "Rien à relancer", flash[:alert]
  end

  test "relancer un·e accompagnant·e de pack est refusé — sa place est payée" do
    travel_to(AUJOURDHUI)
    olivier = Participant.joins(:contact).find_by(contacts: { first_name: "Octave" })

    assert_no_enqueued_emails do
      post remind_deposit_participant_path(olivier.recording)
    end
    assert_match "Rien à relancer", flash[:alert]
  end

  # ── LA CAPACITÉ DU FORMULAIRE PUBLIC ───────────────────────────────────────

  test "une inscription abandonnée depuis plus de 24 h rend sa place" do
    travel_to(AUJOURDHUI)
    # 8 places. Prises : Jules, Patricia, Octave = 3. Valère et Cécile attendent leur
    # acompte depuis plus de 24 h : ils ne tiennent plus rien.
    assert_equal 5, @cat.reload.spots_left, "sur le commit de base : 3 — Valère et Cécile tenaient encore leur place"
    assert_equal 3, @cat.occupied_spots
    assert_not @cat.full?
  end

  test "une inscription de moins de 24 h garde sa place pendant qu'elle paie" do
    travel_to(AUJOURDHUI)
    fraiche = inscrire("Zoé", "Pressée")
    fraiche.payments.create!(amount_cents: 20_000, status: "pending", kind: "deposit")

    assert_equal 4, @cat.reload.spots_left, "la réservation courte tient"
    assert_equal 4, @cat.occupied_spots
  end

  test "le formulaire public refuse une place quand tout est pris ou réservé" do
    travel_to(AUJOURDHUI)
    @cat.update!(quota: 3) # exactement les 3 places prises

    assert_no_difference "Participant.count" do
      post public_inscription_path(@list.ensure_registration_token!), params: { participant: {
        contact_name: "Trop Tard", email: "troptard@example.com", phone: "0470 12 34 56",
        terms: "1", pricing: "cat-#{@cat.id}", payment_type: "deposit"
      } }
    end
    assert_response :unprocessable_entity
  end

  private

  def inscrire(first, last, pack_seat: false, companion_of: nil)
    contact = @hub.contacts.create!(kind: "person", first_name: first, last_name: last,
                                    email: "#{first.parameterize}@example.com")
    participant = Participant.new(contact: contact, participant_category: @cat, status: "registered",
                                  source: "form", pack_seat: pack_seat, companion_of_participant: companion_of)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list_rec,
                       recordable: participant, title: contact.display_name)
    participant
  end
end
