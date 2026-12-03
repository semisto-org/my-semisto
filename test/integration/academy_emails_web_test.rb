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

    @ada = inscrire!("Ada", "ada@example.com")
    @bruno = inscrire!("Bruno", "bruno@example.com")

    # Une séance datée : elle porte le rappel du journal ET les dates à venir.
    @seance = seance!("Week-end 1", Time.zone.local(2026, 10, 3, 9), Time.zone.local(2026, 10, 4, 17))

    # LE JOURNAL DE DÉPART — trois envois, dans un ordre chronologique connu.
    @confirmation = journaliser!(@ada, "confirmation", at: Time.zone.local(2026, 8, 1, 9, 15))
    @rappel = journaliser!(@ada, "reminder", at: Time.zone.local(2026, 9, 26, 8, 0), session: @seance)
    @paylink = journaliser!(@bruno, "payment_link", at: Time.zone.local(2026, 9, 30, 17, 42), manual: true)
  end

  # ── 1. LE JOURNAL ───────────────────────────────────────────────────────────

  test "un membre du projet SANS grant lit le journal des emails de sa formation" do
    assert_not @user.granted?("academio", hub: @hub), "le test perd son sens avec le grant academio"

    get participant_list_emails_path(@list)
    assert_response :success
    assert_select "h1", text: I18n.t("training.emails.title")
    # 2026-10-28 — pas de fil qui remonte au projet : on reste dans Academy.
    assert_select "[data-testid=perma-crumbs]", count: 0
    assert_select "[data-testid=emails-journal]"
    assert_select "[data-testid=email-row]", 3
  end

  test "le journal se lit du PLUS RÉCENT au plus ancien" do
    get participant_list_emails_path(@list)
    dates = css_select("[data-testid=email-sent-at]").map { |td| td.text.strip }
    assert_equal [ "30/09/2026 à 17:42", "26/09/2026 à 08:00", "01/08/2026 à 09:15" ], dates
  end

  test "chaque ligne dit le participant, le type EN FRANÇAIS, la séance et l'origine" do
    get participant_list_emails_path(@list)

    ligne = css_select("[data-testid=email-row][data-email-kind=reminder]").first
    assert_not_nil ligne
    assert_includes ligne.text, "Ada MARTIN" # #1176 (ISC-1104)
    assert_includes ligne.text, I18n.t("training.emails.kinds.reminder")
    assert_includes ligne.text, "Week-end 1"
    assert_includes ligne.text, I18n.t("training.emails.automatic")
    # Le nom mène à l'inscription : le geste qui suit la lecture est toujours
    # « ouvrir cette personne ».
    assert_select "[data-testid=email-row][data-email-kind=reminder] a[href=?]",
      edit_participant_path(@ada), text: "Ada MARTIN"

    # Un envoi manuel se distingue à l'œil : il est le seul qui puisse se refaire.
    manuel = css_select("[data-testid=email-row][data-email-kind=payment_link]").first
    assert_includes manuel.text, I18n.t("training.emails.manual")
    # …et une confirmation automatique n'a pas de séance : un tiret court, pas un vide.
    confirmation = css_select("[data-testid=email-row][data-email-kind=confirmation]").first
    assert_includes confirmation.text, "–"
  end

  test "le filtre par TYPE ne garde que ce type" do
    get participant_list_emails_path(@list, kind: "payment_link")
    assert_response :success
    assert_select "[data-testid=email-row]", 1
    assert_select "[data-testid=email-row][data-email-kind=payment_link]", 1
    assert_select "[data-testid=filter-reset]"
  end

  test "le filtre par PARTICIPANT ne garde que ses envois" do
    get participant_list_emails_path(@list, participant: @ada.id)
    assert_response :success
    assert_select "[data-testid=email-row]", 2
    assert_select "[data-testid=email-row][data-email-kind=payment_link]", 0
  end

  test "un filtre sans résultat le DIT, il ne rend pas un tableau vide" do
    get participant_list_emails_path(@list, kind: "feedback")
    assert_response :success
    assert_select "[data-testid=emails-journal]", 0
    assert_select "[data-testid=emails-no-result]", text: I18n.t("training.emails.no_result")
  end

  test "un filtre inconnu ne vide pas l'écran en silence" do
    get participant_list_emails_path(@list, kind: "n-importe-quoi", participant: "999999")
    assert_response :success
    assert_select "[data-testid=email-row]", 3
    assert_select "[data-testid=filter-reset]", 0
  end

  test "sans aucun envoi, une phrase — jamais un tableau vide ni une matrice vide" do
    AcademyEmailDelivery.delete_all

    # Temps figé avant la séance (3-4 oct. 2026) : sans ça, « ce qui va partir »
    # se vide dès que le dernier envoi prévu est passé, et le test casse au
    # calendrier (5 oct. 2026), pas au code.
    travel_to Time.zone.local(2026, 9, 1, 10) do
      get participant_list_emails_path(@list)
      assert_response :success
      assert_select "[data-testid=empty-state]", text: /#{Regexp.escape(I18n.t('training.emails.empty_heading'))}/
      assert_select "[data-testid=emails-journal]", 0
      assert_select "[data-testid=emails-matrix]", 0
      # …mais « ce qui va partir » reste rendu : c'est justement là qu'on vient
      # vérifier ce qui est prévu quand rien n'est encore parti.
      assert_select "[data-testid=emails-upcoming]"
    end
  end

  # ── 2. LA MATRICE « QUI A REÇU QUOI » ───────────────────────────────────────

  test "la matrice coche ce qui est parti et pointe ce qui ne l'est pas" do
    get participant_list_emails_path(@list)
    assert_select "[data-testid=emails-matrix]"
    assert_select "[data-testid=matrix-row]", 2

    lignes = css_select("[data-testid=matrix-row]")
    ada = lignes.find { |l| l.text.include?("Ada") }
    bruno = lignes.find { |l| l.text.include?("Bruno") }

    assert_equal "✓", cellule(ada, "confirmation")
    assert_equal "✓", cellule(ada, "reminder")
    assert_equal "·", cellule(ada, "payment_link")
    assert_equal "·", cellule(bruno, "confirmation"), "Bruno n'a JAMAIS reçu sa confirmation — c'est ce qu'on vient voir"
    assert_equal "✓", cellule(bruno, "payment_link")
  end

  test "la matrice porte la DATE de l'envoi au survol" do
    get participant_list_emails_path(@list)
    assert_select "[data-testid=matrix-cell][data-matrix-kind=confirmation] span[title=?]",
      I18n.t("training.emails.sent_on", date: "01/08/2026 à 09:15")
  end

  test "la matrice ne suit PAS le filtre du journal" do
    get participant_list_emails_path(@list, kind: "payment_link")
    assert_select "[data-testid=email-row]", 1
    ada = css_select("[data-testid=matrix-row]").find { |l| l.text.include?("Ada") }
    assert_equal "✓", cellule(ada, "confirmation"),
      "une matrice filtrée dirait « Ada n'a pas reçu sa confirmation » alors qu'elle l'a reçue"
  end

  # ── 3. CE QUI VA PARTIR (ISC-857) ───────────────────────────────────────────

  test "les dates à venir sont celles du JOB : J-7 pour le rappel et le solde, J+1 pour le retour" do
    travel_to Time.zone.local(2026, 9, 1, 10) do
      get participant_list_emails_path(@list)
      assert_response :success
      assert_select "[data-testid=emails-upcoming]"
      assert_select "[data-testid=upcoming-row]", 1
      assert_select "[data-testid=upcoming-cell][data-upcoming-kind=reminder]", text: /26 sept\. 2026/
      assert_select "[data-testid=upcoming-cell][data-upcoming-kind=balance]", text: /26 sept\. 2026/
      assert_select "[data-testid=upcoming-cell][data-upcoming-kind=feedback]", text: /5 oct\. 2026/
    end
  end

  test "une séance PASSÉE n'annonce plus rien" do
    travel_to Time.zone.local(2026, 12, 1, 10) do
      get participant_list_emails_path(@list)
      assert_select "[data-testid=upcoming-row]", 0
      assert_select "[data-testid=emails-upcoming-empty]", text: I18n.t("training.emails.upcoming_none")
    end
  end

  test "un email désactivé au TYPE le dit, au lieu d'annoncer une date qui ne viendra jamais" do
    @type.update!(email_settings: { "reminder" => "0" })

    travel_to Time.zone.local(2026, 9, 1, 10) do
      get participant_list_emails_path(@list)
      assert_select "[data-testid=email-setting][data-setting-kind=reminder][data-setting-enabled=false]"
      assert_select "[data-testid=email-setting][data-setting-kind=feedback][data-setting-enabled=true]"
      assert_select "[data-testid=upcoming-cell][data-upcoming-kind=reminder]",
        text: /#{Regexp.escape(I18n.t('training.emails.disabled'))}/
      assert_select "[data-testid=upcoming-cell][data-upcoming-kind=balance]", text: /26 sept\. 2026/
    end
  end

  test "sans type d'activité, l'écran dit que tout est activé par défaut" do
    @activity.update!(training_type: nil)

    get participant_list_emails_path(@list)
    assert_select "[data-testid=emails-no-type]", text: I18n.t("training.emails.settings_none")
    assert_select "[data-testid=email-setting][data-setting-enabled=false]", 0
  end

  test "le lien vers le type n'existe qu'avec le grant academio — et aucun 403 sans lui" do
    get participant_list_emails_path(@list)
    assert_response :success
    assert_select "[data-testid=open-training-type]", 0

    InterfaceGrant.create!(user: @user, hub: @hub, interface: "academio", granted_by: @user)
    get participant_list_emails_path(@list)
    assert_select "[data-testid=open-training-type][href=?]", edit_academio_type_path(@type)
  end

  # ── 4. LA PORTE SUR LA PAGE DE L'OUTIL ──────────────────────────────────────

  test "la porte « Emails » de l'outil porte son compte d'envois" do
    get participant_list_path(@list)
    assert_response :success
    assert_select "[data-testid=open-emails][href=?]", participant_list_emails_path(@list)
    assert_select "[data-testid=emails-door-count]", text: "3"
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
    get edit_participant_path(@ada)
    assert_response :success
    assert_select "[data-testid=registration-emails]"
    assert_select "[data-testid=registration-email-row]", 2
    assert_select "[data-testid=registration-email-row][data-email-kind=reminder]", text: /Week-end 1/
    assert_select "[data-testid=open-emails-journal][href=?]", participant_list_emails_path(@list)
  end

  test "une inscription sans aucun envoi le dit" do
    get edit_participant_path(@bruno)
    AcademyEmailDelivery.delete_all
    get edit_participant_path(@bruno)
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
    envoye = ActionMailer::Base.deliveries.last
    assert_not_nil envoye
    assert_equal [ "ada@example.com" ], envoye.to
  end

  test "le renvoi écrit une ligne MANUELLE et laisse l'idempotence automatique intacte" do
    assert_difference -> { AcademyEmailDelivery.where(participant: @ada.recordable, kind: "confirmation").count }, 1 do
      post resend_confirmation_participant_path(@ada)
    end
    ligne = AcademyEmailDelivery.where(participant: @ada.recordable, kind: "confirmation").order(:sent_at).last
    assert ligne.manual, "le renvoi doit être marqué manuel"
    # La confirmation AUTOMATIQUE reste consommée : le cycle de vie ne renverra
    # jamais rien de son côté, quoi qu'on fasse à la main.
    assert_not AcademyEmailDelivery.record_once!(participant: @ada.recordable, kind: "confirmation")
  end

  test "le renvoi apparaît dans le journal de la formation, marqué manuel" do
    post resend_confirmation_participant_path(@ada)
    get participant_list_emails_path(@list, kind: "confirmation")
    assert_select "[data-testid=email-row]", 2
    assert_select "[data-testid=email-row] [data-testid=email-origin]",
      text: I18n.t("training.emails.manual"), count: 1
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
    sans_email = inscrire!("Chloé", nil)

    get edit_participant_path(sans_email)
    assert_select "[data-testid=resend-confirmation]", 0

    assert_no_enqueued_emails do
      post resend_confirmation_participant_path(sans_email)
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
    sign_in_as membre_simple!
    post switch_hub_path(@hub)

    get participant_list_emails_path(@list)
    assert_response :not_found

    assert_no_enqueued_emails do
      post resend_confirmation_participant_path(@ada)
    end
    assert_response :not_found
  end

  test "une formation d'un autre hub tombe en 404" do
    autre_hub = hubs(:catalunya)
    Membership.find_or_create_by!(user: @user, hub: autre_hub) { |m| m.role = "member" }
    projet = Project.create!(hub: autre_hub, name: "Formació", kind: "academy", creator: @user, access: "all_access")
    liste = projet.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording

    # Session restée sur Wallonie : l'id catalan ne résout pas.
    get participant_list_emails_path(liste)
    assert_response :not_found
  end

  test "un membre d'un AUTRE hub ne voit pas ce journal" do
    autre_hub = hubs(:catalunya)
    etranger = users(:one)
    Membership.find_or_create_by!(user: etranger, hub: autre_hub) { |m| m.role = "member" }

    sign_in_as etranger
    post switch_hub_path(autre_hub)
    get participant_list_emails_path(@list)
    assert_response :not_found
  end

  test "un projet NON-academy n'a pas de sous-page Emails, ni sa porte" do
    cercle = Project.create!(hub: @hub, name: "Cercle des jardiniers", kind: "circle",
                             creator: @user, access: "all_access")
    cercle.project_memberships.create!(user: @user)
    liste = cercle.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording

    get participant_list_emails_path(liste)
    assert_response :not_found

    get participant_list_path(liste)
    assert_response :success
    assert_select "[data-testid=open-emails]", 0
  end

  private

  # Un membre ordinaire du hub, sans aucun projet ni grant.
  def membre_simple!
    user = User.create!(email_address: "passante@example.com", password: "password", password_confirmation: "password")
    Membership.create!(user: user, hub: @hub, role: "member")
    user
  end

  def inscrire!(prenom, email)
    contact = @hub.contacts.create!(kind: "person", first_name: prenom, last_name: "Martin", email: email)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: Participant.new(contact: contact, status: "confirmed", source: "manual"),
      title: contact.display_name)
  end

  def seance!(titre, starts_at, ends_at = nil)
    Recording.compose!(bucket: @activity, creator: @user,
      recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at),
      title: titre).recordable
  end

  def journaliser!(participant_rec, kind, at:, session: nil, manual: false)
    AcademyEmailDelivery.create!(participant: participant_rec.recordable, kind: kind,
                                 schedule_entry: session, sent_at: at, manual: manual)
  end

  # Le glyphe d'une case de la matrice pour un type donné, sur une ligne donnée.
  def cellule(ligne, kind)
    ligne.css("[data-testid=matrix-cell][data-matrix-kind=#{kind}]").text.strip
  end
end
