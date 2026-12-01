require "test_helper"

# ISC-864/865 (#1024) — TERMINER LA RÉUNION SE VOIT CHEZ LES PARTICIPANTS.
#
# Le défaut réparé : `end_meeting!` ne diffusait que sur `[entry, :projection]`
# — le mur — alors que la page de réunion est abonnée à `[entry, :meeting]`.
# Seul l'organisateur, redirigé par son propre POST, voyait la page à jour.
#
# Ce qui part désormais n'est pas un rechargement mais une PROPOSITION de
# recharger, dans une cible dédiée et étroite. Ce banc prouve les trois choses
# qui font la feature : le bon flux, la cible étroite, et l'origine MODÈLE de la
# diffusion (l'API la produit sans que le contrôleur web ait rien gagné).
class MeetingEndedNoticeWebTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  setup do
    @orga = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.hours.from_now.change(min: 0)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
  end

  def flux_meeting = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :meeting ])
  def flux_projection = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :projection ])

  # ── La diffusion (ISC-864) ──────────────────────────────────────────────────

  test "terminer diffuse sur le flux de la PAGE en plus de celui du mur" do
    @entry.start_meeting!(@orga)

    assert_broadcasts flux_projection, 1 do
      assert_broadcasts flux_meeting, 1 do
        @entry.end_meeting!(@orga)
      end
    end
  end

  test "la charge utile vise la cible dédiée, nomme qui a terminé et porte les deux gestes" do
    @entry.start_meeting!(@orga)
    charge = capture_broadcasts(flux_meeting) { @entry.end_meeting!(@orga) }.last.to_s

    assert_includes charge, "meeting_ended_notice", "la diffusion doit viser la cible dédiée de la page"
    assert_includes charge, ActionView::RecordIdentifier.dom_id(@entry, :meeting_ended_notice)
    assert_includes charge, @orga.display_name, "la bannière nomme qui a terminé"
    assert_includes charge, "Recharger la page"
    assert_includes charge, "Plus tard"
    assert_includes charge, "meeting-ended-pill", "la pastille de repli voyage avec la bannière"

    # La cible est ÉTROITE : c'est un `update` d'un conteneur dédié, jamais un
    # remplacement de la page ou d'une large section — ce qui reviendrait à un
    # rechargement déguisé et emporterait les saisies en cours.
    assert_match(/action="update"/, charge)
    refute_includes charge, "data-testid=\"meeting-columns\"",
      "la diffusion ne doit pas rejouer les colonnes de la réunion"
  end

  test "le mur garde sa diffusion à lui, avec son propre gabarit" do
    @entry.start_meeting!(@orga)
    charge = capture_broadcasts(flux_projection) { @entry.end_meeting!(@orga) }.last.to_s

    assert_includes charge, ActionView::RecordIdentifier.dom_id(@entry, :projection_stream)
    refute_includes charge, "meeting-ended-notice",
      "la bannière de la page n'a rien à faire sur un écran lu à cinq mètres"
  end

  # ── Les deux portes (règle spine) ───────────────────────────────────────────

  test "terminer PAR L'API diffuse pareil — la diffusion vient du modèle" do
    @entry.start_meeting!(@orga)
    jeton = ApiToken.create!(user: @orga, hub: @hub, name: "banc", scopes: %w[projecto])

    assert_broadcasts flux_meeting, 1 do
      post "/api/v1/recordings/#{@recording.id}/meeting_end",
           headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    end
    assert_response :success
    assert @entry.reload.meeting_ended?
  end

  # ── La page (ISC-864) ───────────────────────────────────────────────────────

  test "pendant la réunion la page rend la cible, VIDE" do
    @entry.start_meeting!(@orga)
    sign_in_as @lecteur
    post switch_hub_path(@hub)

    get schedule_entry_path(@recording)
    assert_response :success
    assert_select "##{ActionView::RecordIdentifier.dom_id(@entry, :meeting_ended_notice)}" do |cible|
      assert_empty cible.first.children.to_s.strip, "la cible reste vide tant que la réunion tourne"
    end
    assert_select "[data-testid=meeting-banner]", 1, "le bandeau « réunion en cours » est le repère d'état"
    assert_select "[data-testid=meeting-ended-notice]", false, "aucune bannière avant la fin"
  end

  # ── La garde anti-rechargement imposé (ISC-865) ─────────────────────────────
  #
  # Une règle de comportement qu'un test de rendu ne peut pas tenir : elle porte
  # sur ce que le code NE FAIT PAS. On la lit donc dans la source livrée.

  test "le contrôleur de la bannière ne recharge jamais tout seul" do
    # Les commentaires du fichier PARLENT de ce qu'il ne fait pas (« aucune
    # minuterie », « jamais confirm() ») — les garder ferait échouer la garde
    # sur sa propre explication. On lit le CODE, lignes de commentaire retirées.
    source = Rails.root.join("app/javascript/controllers/meeting_ended_notice_controller.js")
                       .read.gsub(%r{^\s*//.*$}, "")

    assert_no_match(/setTimeout|setInterval/, source,
      "aucune minuterie : « Plus tard » doit pouvoir durer toute la réunion suivante")
    assert_no_match(/\bconfirm\s*\(/, source, "l'app utilise <dialog>, jamais confirm()")
    assert_equal 1, source.scan(/location\.reload/).size,
      "un seul rechargement dans le fichier, celui du geste explicite"
    assert_match(/reload\(\)\s*\{\s*window\.location\.reload\(\)\s*\}/m, source,
      "le rechargement vit dans l'action `reload`, jamais dans `connect`")
    assert_no_match(/connect\(\)\s*\{[^}]*location\.reload/m, source)

    partial = Rails.root.join("app/views/schedule_entries/_meeting_ended_notice.html.erb").read
    assert_no_match(/auto-dismiss|http-equiv/, partial,
      "l'information est PERSISTANTE : ni auto-effacement, ni meta refresh")
  end
end
