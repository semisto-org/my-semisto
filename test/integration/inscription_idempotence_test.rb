require "test_helper"

# #704 — une personne ne s'inscrit qu'UNE fois à une liste de participants.
#
# Le défaut observé le 2026-08-08 (liste 5099) : une inscrite lance un Bancontact,
# ne le mène pas à bout, revient au formulaire pour choisir le virement — et se
# retrouve inscrite deux fois, avec deux paiements en attente, deux e-mails et deux
# places consommées sur le quota. Le parcours est légitime : re-soumettre le
# formulaire est le seul geste que l'app offre pour changer de moyen de paiement.
#
# L'invariant vit donc sur la SPINE (`Recording#participant_unique_in_list`) — pas
# dans le contrôleur public, que l'API et l'encodage manuel contourneraient. Les
# trois chemins d'écriture sont prouvés ici.
class InscriptionIdempotenceTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @activity = Project.create!(hub: @hub, name: "Formation focus 2027", kind: "academy",
      registration_mode: "open", academy_status: "planned", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list_rec = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @list = @list_rec.recordable
    @cat = Recording.compose!(bucket: @activity, creator: @user, parent: @list_rec,
      recordable: ParticipantCategory.new(label: "Adulte", price_cents: 12000, deposit_cents: 3000)).recordable
    @token = @list.ensure_registration_token!
  end

  def submit(email: "patricia@example.com", name: "Patricia Fischbach", **extra)
    post public_inscription_path(@token), params: { participant: {
      contact_name: name, email: email, phone: "0470 12 34 56", terms: "1",
      participant_category_id: @cat.id, payment_type: "full"
    }.merge(extra) }
  end

  def participant_for(email)
    contact = @hub.contacts.people.find_by(email: email)
    Participant.find_by(contact_id: contact.id)
  end

  # ── Formulaire public ──────────────────────────────────────────────────

  test "une seconde soumission ne crée ni participant, ni paiement, ni e-mail" do
    submit
    assert_equal 1, Participant.joins(:contact).where(contacts: { email: "patricia@example.com" }).count

    assert_no_difference [ "Participant.count", "Payment.count", "Contact.count" ] do
      assert_no_enqueued_emails { submit }
    end
  end

  test "la seconde soumission renvoie sur le paiement de l'inscription EXISTANTE" do
    submit
    payment = participant_for("patricia@example.com").payments.sole

    submit
    # Elle repart de sa propre page de paiement, où les trois modes (Bancontact,
    # carte, virement) sont offerts : changer d'avis reste possible sans doublon.
    assert_redirected_to public_payment_path(payment.pay_token)
    assert_equal I18n.t("public.inscription.already_registered_pay"), flash[:notice]
  end

  test "inscription sans montant dû : la seconde soumission explique, sans page de remerciement trompeuse" do
    gratuit = Recording.compose!(bucket: @activity, creator: @user, parent: @list_rec,
      recordable: ParticipantCategory.new(label: "Gratuit", price_cents: 0, deposit_cents: 0)).recordable
    submit(participant_category_id: gratuit.id)
    assert_equal 0, Payment.count

    assert_no_difference "Participant.count" do
      submit(participant_category_id: gratuit.id)
    end
    assert_response :unprocessable_entity
    assert_select "[data-testid=flash]", text: I18n.t("public.inscription.already_registered")
    assert_select "[data-testid=inscription-form]"
  end

  test "deux personnes différentes s'inscrivent normalement — aucune régression" do
    assert_difference "Participant.count", 2 do
      submit(email: "patricia@example.com", name: "Patricia Fischbach")
      submit(email: "olivier@example.com", name: "Octave Maesens")
    end
    assert_redirected_to public_inscription_confirmation_path(@token)
  end

  test "une inscription ANNULÉE ne bloque pas une nouvelle inscription" do
    submit
    participant_for("patricia@example.com").update!(status: "cancelled")

    assert_difference "Participant.count", 1 do
      submit
    end
    assert_redirected_to public_inscription_confirmation_path(@token)
  end

  test "une inscription en CORBEILLE ne bloque pas une nouvelle inscription" do
    submit
    participant_for("patricia@example.com").recording.update!(status: "trashed")

    assert_difference "Participant.count", 1 do
      submit
    end
    assert_redirected_to public_inscription_confirmation_path(@token)
  end

  # ── Packs multi-personnes (accompagnant·e·s) ───────────────────────────

  def create_duo_pack
    pack = Recording.compose!(bucket: @activity, creator: @user, parent: @list_rec,
      recordable: TrainingPack.new(name: "Duo", price_cents: 20000, deposit_cents: 5000)).recordable
    pack.training_pack_items.create!(participant_category: @cat, quantity: 2)
    pack
  end

  def submit_duo
    post public_inscription_path(@token), params: { participant: {
      contact_name: "Patricia Fischbach", email: "patricia@example.com", phone: "0470 12 34 56", terms: "1",
      pricing: "pack-#{create_or_reuse_pack.id}",
      companion_names: [ "Octave Maesens" ], companion_emails: [ "olivier@example.com" ],
      payment_type: "full"
    } }
  end

  def create_or_reuse_pack = @pack ||= create_duo_pack

  test "pack Duo soumis deux fois : 2 participants au total, pas 4" do
    assert_difference "Participant.count", 2 do
      submit_duo
    end
    assert_no_difference [ "Participant.count", "Payment.count" ] do
      submit_duo
    end
  end

  test "un·e accompagnant·e déjà inscrit·e seul·e n'est pas dupliqué·e par le pack" do
    # Octave s'inscrit d'abord seul ; Patricia prend ensuite un Duo en le nommant.
    submit(email: "olivier@example.com", name: "Octave Maesens")

    # Un seul participant de plus : Patricia. Octave garde son inscription initiale.
    assert_difference "Participant.count", 1 do
      submit_duo
    end
    assert_equal 1, Participant.joins(:contact).where(contacts: { email: "olivier@example.com" }).count
  end

  # ── API privée (/api/v1/recordings) ────────────────────────────────────

  test "API : un participant en doublon sur la même liste est refusé en 422 avec son code" do
    submit
    contact = @hub.contacts.people.find_by(email: "patricia@example.com")
    api_token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: [ "projecto" ])

    assert_no_difference "Participant.count" do
      post "/api/v1/recordings",
        params: { type: "Participant", project_id: @activity.id, parent_id: @list_rec.id,
                  contact_id: contact.id, participant_category_id: @cat.id },
        headers: { "Authorization" => "Bearer #{api_token.raw_token}" }
    end
    assert_response :unprocessable_content
    assert_equal "participant_already_registered", response.parsed_body.dig("error", "code")
  end

  test "API : un contact non encore inscrit passe normalement" do
    contact = @hub.contacts.people.create!(kind: "person", first_name: "Octave", last_name: "Maesens",
      email: "olivier@example.com")
    api_token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: [ "projecto" ])

    assert_difference "Participant.count", 1 do
      post "/api/v1/recordings",
        params: { type: "Participant", project_id: @activity.id, parent_id: @list_rec.id,
                  contact_id: contact.id, participant_category_id: @cat.id },
        headers: { "Authorization" => "Bearer #{api_token.raw_token}" }
    end
    assert_response :created
  end

  # ── Encodage manuel par l'équipe ───────────────────────────────────────

  test "encodage manuel : un doublon est refusé avec un message lisible" do
    submit
    sign_in_as(@user)
    post switch_hub_path(@hub)

    assert_no_difference "Participant.count" do
      post participant_list_participants_path(@list_rec), params: { participant: {
        first_name: "Patricia", last_name: "Fischbach", email: "patricia@example.com",
        participant_category_id: @cat.recording.id
      } }
    end
    assert_redirected_to participant_list_path(@list_rec)
    assert_equal I18n.t("errors.participant.already_registered"), flash[:alert]
  end

  test "encodage manuel : une personne non inscrite passe normalement" do
    sign_in_as(@user)
    post switch_hub_path(@hub)

    assert_difference "Participant.count", 1 do
      post participant_list_participants_path(@list_rec), params: { participant: {
        first_name: "Octave", last_name: "Maesens", email: "olivier@example.com",
        participant_category_id: @cat.recording.id
      } }
    end
    assert_equal I18n.t("flash.participants.registered"), flash[:notice]
  end
end
