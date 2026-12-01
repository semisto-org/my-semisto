require "test_helper"

# Étape Stratégie (Q4 2026-07-06) — Legacy::StrategyArchiveImporter : archive
# APLATIE en Documents (un par délibération/proposition/framework/ressource/axe,
# tables enfants fondues dans le corps du parent), dossiers par famille.
class LegacyStrategyArchiveImporterTest < ActiveSupport::TestCase
  LEGACY_CREATED = Time.zone.parse("2024-02-01 10:00:00")
  LEGACY_UPDATED = Time.zone.parse("2024-05-20 16:00:00")

  setup do
    @hub = hubs(:wallonie)
    @creator = users(:one)
    @eric = Member.create!(name: "Eric Renaux", email: "eric@example.org", locale: "fr")
    LegacyRef.link!("members", 26, @eric)
  end

  def importer = Legacy::StrategyArchiveImporter.new(hub: @hub, creator: @creator)

  def full_args
    {
      deliberations: [ { id: 1, title: "Rémunération des membres", status: "decided",
                         context: "Comment rémunérer ?", outcome: "Adoption du semos",
                         decided_at: LEGACY_UPDATED, opened_at: LEGACY_CREATED,
                         voting_started_at: nil, voting_deadline: nil, created_by_id: 26,
                         created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED } ],
      deliberation_deciders: [ { id: 1, deliberation_id: 1, member_id: 26 } ],
      deliberation_comments: [ { id: 1, deliberation_id: 1, author_id: 26, content: "Je suis pour",
                                 phase_at_creation: "discussion", parent_id: nil, created_at: LEGACY_CREATED } ],
      comment_reactions: [ { id: 1, comment_id: 1, member_id: 26, emoji: "👍" } ],
      proposals: [ { id: 1, deliberation_id: 1, deliberation_title: "Rémunération des membres",
                     author_id: 99, content: "Proposition finale", version: 2,
                     created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED } ],
      proposal_versions: [ { id: 1, proposal_id: 1, version: 1, content: "Premier jet", created_at: LEGACY_CREATED } ],
      reactions: [ { id: 1, proposal_id: 1, member_id: 26, position: "pour", rationale: "cohérent" } ],
      frameworks: [ { id: 1, title: "Charte du collectif", framework_type: "charter", status: "active",
                      version: 1, deliberation_id: 1, deliberation_title: "Rémunération des membres",
                      content: "Texte de la charte", created_by_id: 26,
                      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED } ],
      resources: [ { id: 1, title: "Sociocratie 3.0", resource_type: "article",
                     source_url: "https://example.org/s3", tags: [ "gouvernance" ], pinned: true,
                     summary: "Résumé S3", content: "Contenu S3", created_by_id: 26,
                     created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED } ],
      axes: [ { id: 1, title: "Résilience financière", description: "Diversifier les revenus",
                status: "active", target_year: 2027, progress: 40, created_by_id: 26,
                created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED } ],
      key_results: [ { id: 1, axis_id: 1, title: "100 k€ de locations", metric_type: "number",
                       target_value: 100000, current_value: 25000, status: "on_track", position: 0 } ]
    }
  end

  def ref(table, id) = LegacyRef.for(table, id)&.new_record
  def project = @hub.projects.find_by(name: "Stratégie (archive)")

  test "archive aplatie : un Document par parent, enfants fondus dans le corps" do
    importer.run(**full_args)

    assert_equal "circle", project.kind
    vault = project.tools.find_by(kind: "vault").root_recording
    %w[Délibérations Propositions Frameworks Ressources].each do |title|
      assert vault.children.exists?(recordable_type: "Vault", title: title), "dossier #{title} manquant"
    end
    assert vault.children.exists?(recordable_type: "Vault", title: "Axes & OKR")

    # Délibération : champs + décideurs + commentaires + réactions fondus.
    delib = ref("strategy_deliberations", 1)
    assert_equal "Délibération — Rémunération des membres", delib.recording.title
    assert_equal "Délibérations", delib.recording.parent.title
    body = delib.body.to_s
    assert_includes body, "decided"
    assert_includes body, "Comment rémunérer ?"
    assert_includes body, "Adoption du semos"
    assert_includes body, "Eric Renaux"     # décideur + auteur du commentaire
    assert_includes body, "Je suis pour"    # commentaire aplati
    assert_includes body, "👍"              # réaction aplatie

    # Proposition : versions + positions fondues ; auteur inconnu → fallback.
    proposal = ref("strategy_proposals", 1)
    assert_equal "Proposition — Rémunération des membres", proposal.recording.title
    body = proposal.body.to_s
    assert_includes body, "Proposition finale"
    assert_includes body, "Premier jet"          # historique des versions
    assert_includes body, "pour — cohérent"      # position + argumentaire
    assert_includes body, "Membre legacy #99"    # auteur non résolu, consigné

    # Framework / Ressource / Axe.
    assert_includes ref("strategy_frameworks", 1).body.to_s, "Texte de la charte"
    resource_body = ref("strategy_resources", 1).body.to_s
    assert_includes resource_body, "https://example.org/s3"
    assert_includes resource_body, "Résumé S3"
    axis = ref("strategy_axes", 1)
    body = axis.body.to_s
    assert_includes body, "Diversifier les revenus"
    assert_includes body, "100 k€ de locations"   # key result fondu
    assert_includes body, "25000 / 100000"
  end

  test "timestamps legacy posés à la création" do
    importer.run(**full_args)
    # NB : updated_at d'un Document est re-touché par ActionText à la pose du
    # corps (belongs_to :record, touch: true) — seul created_at porte la
    # fidélité M2 (même comportement que les documents Conceptio).
    assert_equal LEGACY_CREATED, ref("strategy_deliberations", 1).created_at
  end

  test "rejeu × 2 = zéro doublon (projet, dossiers, documents)" do
    imp = importer
    imp.run(**full_args)

    assert_no_difference [ -> { Project.count }, -> { Vault.count }, -> { Document.count },
                           -> { Recording.count }, -> { LegacyRef.count } ] do
      summary = imp.run(**full_args)
      assert_equal 0, summary.values.sum { |r| r[:created] }
    end
  end
end
