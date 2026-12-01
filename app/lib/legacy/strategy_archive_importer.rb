module Legacy
  # Étape Stratégie (Q4 2026-07-06, remplace le lot E) — le contenu strategy_*
  # (11 tables, 103 lignes au snapshot) est exporté APLATI en Documents d'un
  # projet « Stratégie (archive) » du hub (kind: circle, le kind neutre —
  # `hq` est le singleton), outil vault, un DOSSIER par famille :
  #
  #   Délibérations  ← strategy_deliberations (15)  + aplatis : deciders (14),
  #                    comments (9, M5 deleted_at à l'extraction) +
  #                    comment_reactions (2)
  #   Propositions   ← strategy_proposals (10)      + aplatis : versions (14),
  #                    reactions (5)
  #   Frameworks     ← strategy_frameworks (12)
  #   Ressources     ← strategy_resources (6)
  #   Axes & OKR     ← strategy_axes (5)            + aplatis : key_results (11)
  #
  # 48 documents parents + 55 lignes enfants aplaties = 103 lignes couvertes.
  # FIDÉLITÉ TEXTE, pas de reconstruction d'outil (Loomio reste l'outil de
  # transition ; une future app Gouvernance repartirait du dump 2026-07-06).
  # Le blob orphelin Strategy::Deliberation (1) relève du ré-attachement C1.
  class StrategyArchiveImporter
    PROJECT_NAME = "Stratégie (archive)".freeze
    FOLDERS = {
      deliberations: "Délibérations",
      proposals:     "Propositions",
      frameworks:    "Frameworks",
      resources:     "Ressources",
      axes:          "Axes & OKR"
    }.freeze

    attr_reader :hub, :creator, :deliberation_importer, :proposal_importer,
                :framework_importer, :resource_importer, :axis_importer

    def initialize(hub:, creator:)
      @hub = hub
      @creator = creator
    end

    def run(deliberations: [], proposals: [], frameworks: [], resources: [], axes: [],
            key_results: [], deliberation_comments: [], deliberation_deciders: [],
            proposal_versions: [], reactions: [], comment_reactions: [])
      project = ensure_project!
      folders = ensure_folders!(project)

      @deliberation_importer = StrategyArchive::DeliberationImporter.new(
        hub: hub, creator: creator, project: project, parent: folders[:deliberations],
        comments: group(deliberation_comments, :deliberation_id),
        deciders: group(deliberation_deciders, :deliberation_id),
        comment_reactions: group(comment_reactions, :comment_id)
      ).tap { |i| i.run(deliberations) }

      @proposal_importer = StrategyArchive::ProposalImporter.new(
        hub: hub, creator: creator, project: project, parent: folders[:proposals],
        versions: group(proposal_versions, :proposal_id),
        reactions: group(reactions, :proposal_id)
      ).tap { |i| i.run(proposals) }

      @framework_importer = StrategyArchive::FrameworkImporter.new(
        hub: hub, creator: creator, project: project, parent: folders[:frameworks]
      ).tap { |i| i.run(frameworks) }

      @resource_importer = StrategyArchive::ResourceImporter.new(
        hub: hub, creator: creator, project: project, parent: folders[:resources]
      ).tap { |i| i.run(resources) }

      @axis_importer = StrategyArchive::AxisImporter.new(
        hub: hub, creator: creator, project: project, parent: folders[:axes],
        key_results: group(key_results, :axis_id)
      ).tap { |i| i.run(axes) }

      Rails.logger.info("[Legacy::StrategyArchiveImporter] #{summary}")
      summary
    end

    def summary
      {
        deliberations: deliberation_importer&.report&.to_h,
        proposals:     proposal_importer&.report&.to_h,
        frameworks:    framework_importer&.report&.to_h,
        resources:     resource_importer&.report&.to_h,
        axes:          axis_importer&.report&.to_h
      }
    end

    private

    # Le projet d'archive n'a PAS de ligne legacy : idempotence par (hub, kind, nom).
    def ensure_project!
      project = hub.projects.find_by(kind: "circle", name: PROJECT_NAME) ||
                Project.create!(hub: hub, creator: creator, kind: "circle", name: PROJECT_NAME,
                                description: "Archive aplatie du système Stratégie legacy (Q4 2026-07-06).")
      project.install_tool!(kind: "vault", creator: creator) unless project.tools.exists?(kind: "vault")
      project
    end

    # Un dossier (Vault enfant) par famille, trouvé par titre (idempotent).
    def ensure_folders!(project)
      vault = project.tools.find_by(kind: "vault").root_recording
      FOLDERS.transform_values do |title|
        vault.children.find_by(recordable_type: "Vault", title: title) ||
          Recording.compose!(bucket: project, creator: creator, parent: vault,
                             recordable: Vault.new, title: title)
      end
    end

    def group(rows, key)
      Array(rows).map(&:symbolize_keys).group_by { |r| r[key] }
    end
  end
end
