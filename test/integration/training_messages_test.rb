require "test_helper"

# 2026-10-24 — ÉCRIRE AUX PARTICIPANT·ES d'une session Academy, depuis l'onglet
# « Emails » de la formation (demande de Michael).
#
# Ce que ces tests tiennent :
#   1. UN email, comme depuis Gmail : en Cci (À formations@, tout le monde en
#      copie cachée) ou adresses visibles ; reply-to formations@ ; les
#      animateur·rices en Cc ; SANS gabarit (pas de logo) ; le pied dit la page
#      My Semisto de l'activité et l'adresse de connexion.
#   2. Le canal : l'API Gmail de formations@ quand le jeton est là (rien ne part
#      par l'app), sinon l'app AVEC formations@ en copie ; un refus de Google
#      repasse par l'app et le note.
#   3. Les destinataires : les inscriptions vivantes seulement ; une personne
#      décochée n'est pas relancée ; une personne inscrite APRÈS reçoit le
#      rattrapage, à elle seule.
#   4. « Repartir d'un email » propose les emails des sessions de la MÊME activité.
class TrainingMessagesTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper
  include ActiveJob::TestHelper

  # Un faux Google : il répond à l'échange de jeton et à l'envoi, et garde ce
  # qu'on lui a envoyé. Aucun test n'appelle Google.
  class FakeGoogle
    attr_reader :sent

    def initialize(refuse: nil)
      @sent = []
      @refuse = refuse
    end

    def post_form(_url, _params) = { "access_token" => "ya29.test", "expires_in" => 3600 }

    def post_json(url, body, bearer:)
      raise GoogleMeet::ApiError.new("403 Insufficient Permission", code: @refuse) if @refuse

      @sent << { url: url, raw: Base64.urlsafe_decode64(body[:raw]), bearer: bearer }
      { "id" => "18f0gmail#{@sent.size}" }
    end
  end

  setup do
    @hub = hubs(:wallonie)
    @user = users(:two)
    sign_in_as @user
    post switch_hub_path(@hub)

    @type = @hub.training_types.create!(name: "Focus sur mon jardin-forêt")
    @animatrice = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Formatrice", email: "lea@example.com")
    @activity = session!("Focus mars 2027")
    @activity.update!(facilitator_ids: [ @animatrice.id ])
    @list = liste!(@activity)

    @ada = inscrire!(@activity, @list, "Ada", "ada@example.com")
    @bruno = inscrire!(@activity, @list, "Bruno", "bruno@example.com", status: "registered")
    @attente = inscrire!(@activity, @list, "Chloé", "chloe@example.com", status: "waitlist")
    GmailAcademy.reset_token!
  end

  teardown do
    GmailAcademy.transport = nil
    GmailAcademy.reset_token!
  end

  test "le formulaire propose les inscriptions vivantes, les animateur·rices en Cc, et Cci par défaut" do
    get new_participant_list_message_path(@list)
    assert_response :success
    noms = css_select("[data-testid=message-recipient]").map(&:text).join(" ")
    assert_includes noms, "ada@example.com"
    assert_includes noms, "bruno@example.com"
    assert_not_includes noms, "chloe@example.com", "la liste d'attente ne reçoit pas les infos pratiques"
    assert_select "[data-testid=message-cc]", text: /lea@example.com/
    assert_select "input[data-testid=message-mode-bcc][checked]"
    # Sans jeton Gmail, l'écran dit honnêtement par où ça part.
    assert_select "[data-testid=message-channel]", text: I18n.t("training_messages.new.channel_app")
  end

  test "en Cci, UN email part à formations@ avec tout le monde en copie cachée, sans gabarit" do
    perform_enqueued_jobs do
      envoyer!(subject: "Infos pratiques", body: "<p>Rendez-vous à 9 h à la ferme.</p>")
    end

    message = TrainingMessage.last
    assert message.sent?
    assert_equal "mailer", message.channel
    assert_equal 1, ActionMailer::Base.deliveries.size
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ "formations@semisto.org" ], mail.to
    assert_equal %w[ada@example.com bruno@example.com].sort, mail.bcc.sort
    assert_equal [ "lea@example.com" ], mail.cc
    assert_equal [ "formations@semisto.org" ], mail.reply_to
    assert_equal "Infos pratiques", mail.subject
    html = mail.html_part.body.decoded
    assert_includes html, "Rendez-vous à 9 h à la ferme."
    assert_not_includes html, "semisto-logo-email", "aucun gabarit : pas de logo"
    assert_includes html, MySemisto::Routing.activity_url(@activity.id)
    assert_includes mail.text_part.body.decoded, I18n.t("training_messages.mail.footer_login")
    assert_equal 2, message.recipients.delivered.count
  end

  test "adresses visibles : tout le monde en À, formations@ en copie quand l'app envoie" do
    perform_enqueued_jobs { envoyer!(recipients_mode: "visible") }

    mail = ActionMailer::Base.deliveries.last
    assert_equal %w[ada@example.com bruno@example.com].sort, mail.to.sort
    assert_includes mail.cc, "formations@semisto.org"
    assert_includes mail.cc, "lea@example.com"
  end

  test "avec le jeton Gmail, l'email part de formations@ par Gmail — et pas par l'app" do
    google = FakeGoogle.new
    GmailAcademy.transport = google
    with_env("GOOGLE_MEET_CLIENT_ID" => "id", "GOOGLE_MEET_CLIENT_SECRET" => "secret",
             "GMAIL_ACADEMY_REFRESH_TOKEN" => "1//refresh") do
      perform_enqueued_jobs { envoyer!(cc_facilitators: "0") }
    end

    assert_empty ActionMailer::Base.deliveries
    assert_equal 1, google.sent.size
    raw = google.sent.first[:raw]
    assert_match(/^From: Semisto Academy <formations@semisto.org>/, raw)
    assert_match(/^To: formations@semisto.org/, raw)
    assert_match(/^Bcc: .*ada@example.com/m, raw)
    assert_match(/^Reply-To: formations@semisto.org/, raw)
    assert_no_match(/^Cc:/, raw, "Gmail garde l'email dans les Envoyés : pas de copie à soi-même")
    message = TrainingMessage.last
    assert_equal "gmail", message.channel
    assert_equal "18f0gmail1", message.gmail_message_id
  end

  test "un refus de Google repasse par l'app, et le dit" do
    GmailAcademy.transport = FakeGoogle.new(refuse: "PERMISSION_DENIED")
    with_env("GOOGLE_MEET_CLIENT_ID" => "id", "GOOGLE_MEET_CLIENT_SECRET" => "secret",
             "GMAIL_ACADEMY_REFRESH_TOKEN" => "1//refresh") do
      perform_enqueued_jobs { envoyer! }
    end

    message = TrainingMessage.last
    assert message.sent?
    assert_equal "mailer", message.channel
    assert_match(/Gmail a refusé/, message.error)
    assert_equal 1, ActionMailer::Base.deliveries.size
  end

  test "une personne décochée n'est pas relancée ; une inscription arrivée APRÈS reçoit le rattrapage, seule" do
    perform_enqueued_jobs { envoyer!(participant_ids: [ @ada.recordable_id ]) }
    assert_equal [ "ada@example.com" ], ActionMailer::Base.deliveries.last.bcc

    diane = inscrire!(@activity, @list, "Diane", "diane@example.com")
    get participant_list_emails_path(@list)
    assert_select "[data-testid=catch-up-row]", 1
    assert_select "[data-testid=catch-up-row]", text: /Diane/
    assert_select "[data-testid=messages-list] [data-testid=message-row]", 1

    ActionMailer::Base.deliveries.clear
    post participant_list_catch_ups_path(@list), params: { participant_id: diane.id }
    assert_redirected_to participant_list_emails_path(@list)
    assert_equal 1, ActionMailer::Base.deliveries.size
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ "diane@example.com" ], mail.to
    assert_nil mail.bcc
    assert_includes mail.text_part.body.decoded, "diane@example.com", "le pied rappelle SON adresse de connexion"
    assert TrainingMessage.last.recipients.find_by(participant: diane.recordable).catch_up

    get participant_list_emails_path(@list)
    assert_select "[data-testid=catch-up-row]", 0
  end

  test "ignorer un rattrapage ne l'envoie pas et ne le propose plus" do
    perform_enqueued_jobs { envoyer! }
    eve = inscrire!(@activity, @list, "Ève", "eve@example.com")
    ActionMailer::Base.deliveries.clear

    delete participant_list_catch_up_path(@list, eve)
    assert_empty ActionMailer::Base.deliveries
    get participant_list_emails_path(@list)
    assert_select "[data-testid=catch-up-row]", 0
  end

  test "repartir d'un email d'une autre session de la MÊME activité" do
    autre = session!("Focus mars 2026")
    inscrire!(autre, liste!(autre), "Ancien", "ancien@example.com")
    ancien = nil
    perform_enqueued_jobs do
      ancien = Academio::TrainingMessages.compose!(project: autre, author: @user, attributes: { subject: "Infos pratiques 2026", body: "<p>Bottes !</p>" },
                                                   participant_ids: Academio::TrainingMessages.recipients_for(autre).map { |c| c.participant.id },
                                                   cc_facilitators: false)
    end
    assert ancien.reload.sent?
    ailleurs = session!("Taille fruitière", type: @hub.training_types.create!(name: "Taille"))
    inscrire!(ailleurs, liste!(ailleurs), "Zoé", "zoe@example.com")
    perform_enqueued_jobs do
      Academio::TrainingMessages.compose!(project: ailleurs, author: @user, attributes: { subject: "Sécateur", body: "<p>x</p>" },
                                          participant_ids: Academio::TrainingMessages.recipients_for(ailleurs).map { |c| c.participant.id },
                                          cc_facilitators: false)
    end

    get new_participant_list_message_path(@list)
    options = css_select("[data-testid=message-reuse-select] option").map(&:text)
    assert(options.any? { |o| o.include?("Infos pratiques 2026") })
    assert(options.none? { |o| o.include?("Sécateur") }, "une autre activité ne se propose pas")

    get new_participant_list_message_path(@list, from: ancien.id)
    assert_select "input[data-testid=message-subject][value=?]", "Infos pratiques 2026"
    assert_select "[data-testid=message-reused-from]"
  end

  test "un email ne se compose pas sans destinataire" do
    assert_no_difference -> { TrainingMessage.count } do
      envoyer!(participant_ids: [])
    end
    assert_response :unprocessable_entity
  end

  test "une session d'un autre hub est introuvable" do
    autre_hub = hubs(:catalunya)

    projet = Project.create!(hub: autre_hub, name: "Ailleurs", kind: "academy", creator: users(:one), access: "all_access")
    liste = projet.install_tool!(kind: "participant_list", name: "Participants", creator: users(:one)).root_recording
    get new_participant_list_message_path(liste)
    assert_response :not_found
  end

  private

  def envoyer!(subject: "Infos pratiques", body: "<p>Bonjour à toutes et à tous</p>", recipients_mode: "bcc",
               participant_ids: [ @ada.recordable_id, @bruno.recordable_id ], cc_facilitators: "1")
    post participant_list_messages_path(@list), params: {
      training_message: { subject: subject, body: body, recipients_mode: recipients_mode,
                          participant_ids: participant_ids, cc_facilitators: cc_facilitators }
    }
  end

  def session!(name, type: @type)
    projet = Project.create!(hub: @hub, name: name, kind: "academy", academy_status: "confirmed",
                             registration_mode: "closed", creator: @user, access: "invite_only", training_type: type)
    projet.project_memberships.create!(user: @user)
    projet
  end

  def liste!(projet) = projet.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording

  def inscrire!(projet, liste, prenom, email, status: "confirmed")
    contact = @hub.contacts.create!(kind: "person", first_name: prenom, last_name: "Martin", email: email)
    Recording.compose!(bucket: projet, creator: @user, parent: liste,
      recordable: Participant.new(contact: contact, status: status, source: "manual"), title: contact.display_name)
  end

  def with_env(vars)
    previous = vars.keys.index_with { |k| ENV[k] }
    vars.each { |k, v| ENV[k] = v }
    yield
  ensure
    previous.each { |k, v| ENV[k] = v }
  end
end
