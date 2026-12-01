require "test_helper"

# #1075 — CE QUI a raté arrive enfin à l'écran.
#
# Le pipeline nomme chacun de ses arrêts (`Transcription::Pipeline::Failure`
# porte un code) et son commentaire d'entête promet que « l'écran traduit ce
# code en une phrase, jamais une trace nue ». L'écran ne traduisait rien : il
# rendait « Relance quand tu veux » pour les cinq codes, et le nom mourait en
# base. Michael s'est retrouvé devant une réunion en échec sans rien à en
# faire, et le seul chemin de diagnostic passait par la base de prod.
#
# Deux gardes se croisent ici, et c'est ce qui rend le test utile :
#   • la PHRASE ne dépend que du code — elle vit dans `_stream`, qui se rejoue
#     au broadcast HORS requête, donc user-agnostique ;
#   • le DÉTAIL technique (sortie brute de ffmpeg/whisper) demande de savoir qui
#     regarde — il vit dans `_section`, rendu par utilisateur, aux admins du hub.
# Mettre le second dans le premier l'exposerait à tous les lecteurs de la page
# dès qu'un admin en ouvre une.
class TranscriptFailureNamingTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)      # admin du hub wallonie
    @membre = users(:two)     # membre simple : c'est lui qui prouve la garde
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @admin)
    [ @admin, @membre ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @admin).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @admin, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 17)),
      title: "Visio avec Coralie")
    @entry = @recording.recordable
    @entry.update!(meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 11))
    @transcript = MeetingTranscript.create!(schedule_entry: @entry, created_by: @admin)
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def echouer!(code, detail = "ffmpeg: Invalid data found when processing input")
    @transcript.mark_failed!(code, detail)
  end

  def page!
    get schedule_entry_path(@recording)
    assert_response :success
  end

  # ── ISC-980 : chaque code dit ce qui s'est passé ────────────────────────────

  # La liste est ÉCRITE ICI, pas empruntée au modèle : un test qui itère la
  # constante du code testé ne peut pas être rouge avant que la constante
  # existe — il plante au chargement, ce qui ne prouve rien du comportement.
  # L'assertion « aucune dérive » plus bas interdit aux deux listes de diverger.
  # `worker_lost` ajouté par #1092 : ce n'est pas un arrêt DU pipeline mais son
  # absence — le processus a été tué et rien n'a posé d'état terminal. Il passe
  # par la même porte que les autres : une phrase par code, jamais une trace.
  CODES = %w[no_audio ffmpeg_failed whisper_failed diarization_failed pipeline_error worker_lost].freeze

  test "la liste du test et celle du modèle ne dérivent pas" do
    assert_equal CODES.sort, MeetingTranscript::FAILURE_CODES.sort
  end

  CODES.each do |code|
    test "l'écran nomme l'échec #{code}" do
      echouer!(code)
      connecter(@admin)
      page!

      attendue = I18n.t("meeting_transcript.echec.#{code}")
      assert_includes response.body, ERB::Util.html_escape(attendue),
        "la phrase propre à #{code} devrait être rendue"
      # L'invitation à relancer reste — après le diagnostic, pas à sa place.
      assert_includes response.body, ERB::Util.html_escape(I18n.t("meeting_transcript.echec_hint"))
    end
  end

  test "les cinq phrases sont distinctes — sinon nommer ne sert à rien" do
    phrases = CODES.map { |c| I18n.t("meeting_transcript.echec.#{c}") }
    assert_equal phrases.uniq.size, phrases.size
    assert(phrases.none? { |p| p.start_with?("translation missing") })
  end

  test "un code inconnu retombe sur le générique, jamais sur une clé nue" do
    # Le cas d'un pipeline plus récent que cet écran. Le pire résultat possible
    # serait « translation missing: fr.meeting_transcript.echec.xyz » affiché à
    # Michael — pire que le message d'avant, qui au moins était une phrase.
    echouer!("une_panne_que_personne_n_a_encore_ecrite")
    connecter(@admin)
    page!

    assert_includes response.body, ERB::Util.html_escape(I18n.t("meeting_transcript.echec.inconnu"))
    assert_not_includes response.body, "translation missing"
    assert_not_includes response.body, "meeting_transcript.echec"
  end

  test "failure_key ne rend jamais une clé absente du catalogue" do
    (CODES + [ "", nil, "inconnu_total" ]).each do |code|
      @transcript.update!(status: "failed", error_code: code)
      assert I18n.exists?(@transcript.failure_key, :fr), "#{code.inspect} → clé absente"
    end
  end

  # ── ISC-981 : le détail technique, aux admins seulement ─────────────────────

  test "un admin du hub voit le détail technique" do
    echouer!("ffmpeg_failed", "moov atom not found")
    connecter(@admin)
    page!

    assert_select "[data-testid=transcript-error-detail]"
    assert_includes response.body, "moov atom not found"
  end

  test "un membre simple voit la phrase mais pas la trace du serveur" do
    echouer!("ffmpeg_failed", "moov atom not found")
    connecter(@membre)
    page!

    assert_includes response.body, ERB::Util.html_escape(I18n.t("meeting_transcript.echec.ffmpeg_failed"))
    assert_select "[data-testid=transcript-error-detail]", false
    assert_not_includes response.body, "moov atom not found"
  end

  test "sans détail enregistré, aucun bloc technique ne s'ouvre à vide" do
    @transcript.mark_failed!("whisper_failed", nil)
    connecter(@admin)
    page!

    assert_select "[data-testid=transcript-error-detail]", false
  end

  # ── ISC-982 : l'API rend le détail, sous la même garde ──────────────────────

  test "l'API rend error_detail à un admin et le tait aux autres" do
    echouer!("diarization_failed", "sherpa-onnx: embedding model not found")

    admin_token = ApiToken.create!(user: @admin, hub: @hub, name: "cli-admin").raw_token
    get "/api/v1/recordings/#{@recording.id}/transcript",
        headers: { "Authorization" => "Bearer #{admin_token}" }
    assert_response :success
    corps = JSON.parse(response.body)["transcript"]
    assert_equal "diarization_failed", corps["error_code"]
    assert_equal "sherpa-onnx: embedding model not found", corps["error_detail"]

    membre_token = ApiToken.create!(user: @membre, hub: @hub, name: "cli-membre").raw_token
    get "/api/v1/recordings/#{@recording.id}/transcript",
        headers: { "Authorization" => "Bearer #{membre_token}" }
    assert_response :success
    corps = JSON.parse(response.body)["transcript"]
    # Le code reste lisible par tous — c'est lui qui porte le diagnostic ; seule
    # la sortie brute du serveur est gardée.
    assert_equal "diarization_failed", corps["error_code"]
    assert_nil corps["error_detail"]
    assert corps.key?("error_detail"), "la clé existe toujours : c'est sa valeur qui est gardée"
  end
end
