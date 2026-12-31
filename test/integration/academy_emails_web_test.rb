require "test_helper"

# #1018 (ISC-856 / ISC-857) — LES EMAILS D'UNE FORMATION, lisibles depuis l'outil
# par ses membres, SANS grant `academio`.
#
# Ce que ces tests tiennent, dans l'ordre d'importance :
#
#   1. LA RÉPONSE À « JE N'AI RIEN REÇU ». Le journal dit ce qui est parti, à
#      qui, quand, et s'il est parti tout seul ou à la main ; la matrice dit qui
#      n'a rien reçu ; le renvoi renvoie pour de bon (un email enfilé, puis
#      délivré, à la BONNE adresse).
#   2. LE RENVOI NE CASSE PAS LE CYCLE DE VIE. Une ligne manuelle ne consomme
#      pas le jeton d'idempotence de l'envoi automatique — la frontière est
#      tenue au modèle, et re-sondée ici de bout en bout.
#   3. CE QUI VA PARTIR EST LA RÈGLE DU JOB, pas une seconde règle. Les dates
#      J-7 / J+1 s'affichent en Europe/Brussels, et un email désactivé au type
#      le dit plutôt que d'annoncer une date qui ne viendra jamais.
#   4. L'ACCÈS EST CELUI DE LA SPINE. Membre du projet → 200 ; non-membre d'un
#      `invite_only`, hub B, projet non-academy → 404.
class AcademyEmailsWebTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @hub = hubs(:wallonie)
    # `two` est membre SIMPLE du hub et ne porte AUCUN grant : c'est le
    # coordinateur de formation de la règle Michael du 2026-09-01.
    @user = users(:two)
    sign_in_as @user
    post switch_hub_path(@hub)

    @type = @hub.training_types.create!(name: "Cursus")
    @activity = Project.create!(hub: @hub, name: "Forêt-jardin 2026", kind: "academy",
                                academy_status: "confirmed", registration_mode: "closed",
                                creator: @user, access: "invite_only", training_type: @type)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording

    @ada = register!("Ada", "ada@example.com")
    @bruno = register!("Bruno", "bruno@example.com")

    # Une séance datée : elle porte le rappel du journal ET les dates à venir.
    @class_session = class_session!("Week-end 1", Time.zone.local(2026, 10, 3, 9), Time.zone.local(2026, 10, 4, 17))

    # LE JOURNAL DE DÉPART — trois envois, dans un ordre chronologique connu.
    @confirmation = record_log!(@ada, "confirmation", at: Time.zone.local(2026, 8, 1, 9, 15))
    @reminder = record_log!(@ada, "reminder", at: Time.zone.local(2026, 9, 26, 8, 0), session: @class_session)
    @paylink = record_log!(@bruno, "payment_link", at: Time.zone.local(2026, 9, 30, 17, 42), manual: true)
  end

  # ── 1. LA PAGE ──────────────────────────────────────────────────────────────
  # Le journal, ses filtres, la matrice « qui a reçu quoi », ce qui va partir et
  # le lien vers le type sont ceux de l'écran React des e-mails
  # (api_academy_session_emails_test). L'adresse v1 y mène, filtres conservés.

  test "un membre du projet SANS grant est mené au journal React de sa formation" do
    assert_not @user.granted?("academio", hub: @hub), "le test perd son sens avec le grant academio"

    get participant_list_emails_path(@list)
    assert_redirected_to "/app/academy/sessions/#{@list.id}/emails"

    get participant_list_emails_path(@list, kind: "payment_link", participant: @ada.id, autre: "x")
    assert_redirected_to "/app/academy/sessions/#{@list.id}/emails?kind=payment_link&participant=#{@ada.id}"
  end

  # ── 5. LE LIEN DE PAIEMENT MANUEL EST JOURNALISÉ (ISC-856) ──────────────────

  test "envoyer le lien de paiement écrit une ligne MANUELLE — une par envoi" do
    payment = @bruno.recordable.payments.create!(amount_cents: 5_000, status: "pending", kind: "balance")
    assert payment.payable?

    assert_difference -> { AcademyEmailDelivery.where(participant: @bruno.recordable, kind: "payment_link").count }, 2 do
      2.times { post send_payment_link_participant_path(@bruno) }
    end
    assert AcademyEmailDelivery.where(participant: @bruno.recordable, kind: "payment_link").all?(&:manual)
  end

  test "un envoi de lien de paiement REFUSÉ n'écrit rien" do
    assert_no_difference -> { AcademyEmailDelivery.count } do
      post send_payment_link_participant_path(@ada) # aucun paiement en attente
    end
    assert_redirected_to edit_participant_path(@ada)
  end

  # ── 6. « EMAILS REÇUS » ET LE RENVOI (ISC-857) ──────────────────────────────

  test "l'inscription porte le bloc « Emails reçus » et le lien vers le journal" do
    get edit_participant_path(@ada, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=registration-emails]"
    assert_select "[data-testid=registration-email-row]", 2
    assert_select "[data-testid=registration-email-row][data-email-kind=reminder]", text: /Week-end 1/
    assert_select "[data-testid=open-emails-journal][href=?]", participant_list_emails_path(@list)
  end

  test "une inscription sans aucun envoi le dit" do
    get edit_participant_path(@bruno, ancienne: 1)
    AcademyEmailDelivery.delete_all
    get edit_participant_path(@bruno, ancienne: 1)
    assert_select "[data-testid=registration-emails-none]", text: I18n.t("training.emails.received_none")
  end

  test "le renvoi de la confirmation enfile UN email, à la bonne adresse, et le délivre" do
    assert_enqueued_emails 1 do
      post resend_confirmation_participant_path(@ada)
    end
    assert_redirected_to edit_participant_path(@ada)
    assert_equal I18n.t("flash.participants.confirmation_resent", email: "ada@example.com"), flash[:notice]

    # …et l'email part POUR DE BON, à la bonne personne. `assert_enqueued_emails`
    # prouve l'intention ; seul `deliveries` prouve le destinataire.
    perform_enqueued_jobs
    sent = ActionMailer::Base.deliveries.last
    assert_not_nil sent
    assert_equal [ "ada@example.com" ], sent.to
  end

  test "le renvoi écrit une ligne MANUELLE et laisse l'idempotence automatique intacte" do
    assert_difference -> { AcademyEmailDelivery.where(participant: @ada.recordable, kind: "confirmation").count }, 1 do
      post resend_confirmation_participant_path(@ada)
    end
    row = AcademyEmailDelivery.where(participant: @ada.recordable, kind: "confirmation").order(:sent_at).last
    assert row.manual, "le renvoi doit être marqué manuel"
    # La confirmation AUTOMATIQUE reste consommée : le cycle de vie ne renverra
    # jamais rien de son côté, quoi qu'on fasse à la main.
    assert_not AcademyEmailDelivery.record_once!(participant: @ada.recordable, kind: "confirmation")
  end

  test "le renvoi écrit une seconde ligne de journal, marquée manuelle" do
    post resend_confirmation_participant_path(@ada)
    rows = AcademyEmailDelivery.where(participant: @ada.recordable, kind: "confirmation")
    assert_equal 2, rows.count
    assert_equal 1, rows.where(manual: true).count
  end

  test "le renvoi n'est JAMAIS accessible en GET" do
    # La route n'existe qu'en POST : un email réel ne part ni d'un
    # préchargement, ni d'un crawler, ni d'un lien collé dans un chat.
    assert_routing({ method: :post, path: "/participants/#{@ada.id}/resend_confirmation" },
      { controller: "participants", action: "resend_confirmation", id: @ada.id.to_s })

    assert_no_enqueued_emails do
      assert_no_difference -> { AcademyEmailDelivery.count } do
        get "/participants/#{@ada.id}/resend_confirmation"
      end
    end
    assert_not_equal "resend_confirmation", @controller&.action_name
  end

  test "une inscription sans e-mail n'offre pas le renvoi, et le refuse si on le force" do
    without_email = register!("Chloé", nil)

    get edit_participant_path(without_email, ancienne: 1)
    assert_select "[data-testid=resend-confirmation]", 0

    assert_no_enqueued_emails do
      post resend_confirmation_participant_path(without_email)
    end
    assert_equal I18n.t("flash.participants.no_email"), flash[:alert]
  end

  # ── 7. L'ACCÈS ──────────────────────────────────────────────────────────────

  # « Fermer Academy » (décision Michael du 2026-10-05) : une session Academy
  # n'est plus lisible par le reste du hub — exception à #1170. Le non-invité
  # tombe en 404, en lecture comme en écriture.
  test "un non-membre d'un projet invite_only ne lit rien, et ne renvoie rien" do
    # Un membre SIMPLE du hub, membre d'aucun projet. `users(:one)` ne
    # conviendrait pas : il est ADMIN de Wallonie, et un admin voit tout.
    sign_in_as simple_member!
    post switch_hub_path(@hub)

    get participant_list_emails_path(@list)
    assert_response :not_found

    assert_no_enqueued_emails do
      post resend_confirmation_participant_path(@ada)
    end
    assert_response :not_found
  end

  test "une formation d'un autre hub tombe en 404" do
    other_hub = hubs(:catalunya)
    Membership.find_or_create_by!(user: @user, hub: other_hub) { |m| m.role = "member" }
    project = Project.create!(hub: other_hub, name: "Formació", kind: "academy", creator: @user, access: "all_access")
    list = project.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording

    # Session restée sur Wallonie : l'id catalan ne résout pas.
    get participant_list_emails_path(list)
    assert_response :not_found
  end

  test "un membre d'un AUTRE hub ne voit pas ce journal" do
    other_hub = hubs(:catalunya)
    foreign = users(:one)
    Membership.find_or_create_by!(user: foreign, hub: other_hub) { |m| m.role = "member" }

    sign_in_as foreign
    post switch_hub_path(other_hub)
    get participant_list_emails_path(@list)
    assert_response :not_found
  end

  test "un projet NON-academy n'a pas de sous-page Emails" do
    circle = Project.create!(hub: @hub, name: "Cercle des jardiniers", kind: "circle",
                             creator: @user, access: "all_access")
    circle.project_memberships.create!(user: @user)
    list = circle.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording

    get participant_list_emails_path(list)
    assert_response :not_found
  end

  private

  # Un membre ordinaire du hub, sans aucun projet ni grant.
  def simple_member!
    user = User.create!(email_address: "passante@example.com", password: "password", password_confirmation: "password")
    Membership.create!(user: user, hub: @hub, role: "member")
    user
  end

  def register!(first_name, email)
    contact = @hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Martin", email: email)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: Participant.new(contact: contact, status: "confirmed", source: "manual"),
      title: contact.display_name)
  end

  def class_session!(title, starts_at, ends_at = nil)
    Recording.compose!(bucket: @activity, creator: @user,
      recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at),
      title: title).recordable
  end

  def record_log!(participant_rec, kind, at:, session: nil, manual: false)
    AcademyEmailDelivery.create!(participant: participant_rec.recordable, kind: kind,
                                 schedule_entry: session, sent_at: at, manual: manual)
  end

  # Le glyphe d'une case de la matrice pour un type donné, sur une ligne donnée.
  def cell(row, kind)
    row.css("[data-testid=matrix-cell][data-matrix-kind=#{kind}]").text.strip
  end
end
