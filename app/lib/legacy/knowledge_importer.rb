module Legacy
  # Étape Knowledge (lot B, arbitrage 2026-07-02 i) — la base de connaissances
  # legacy (`knowledge_*`, ≠ Notion) migre en Documents d'un projet dédié du HQ :
  # projet « Base de connaissances (archive) » (kind: circle — le kind NEUTRE de
  # l'app, cf. ProjectsController#new ; `hq` est le singleton du hub), outil
  # vault, sections → DOSSIERS du vault (Vault enfants — supporté par le modèle
  # et l'UI, cf. VaultsController#@subfolders), articles → Documents.
  #
  #   1. knowledge_section → Vault (dossier)   ← racine de rangement
  #   2. knowledge_topic   → Document          ← besoin de la section (sinon racine)
  #
  # FIDÉLITÉ M3 (corps) — deux formats constatés au snapshot :
  #   • 94 articles HTML (~92 Ko) → body ActionText DIRECT (conversion nulle) ;
  #   • 104 dumps Notion (~1,4 Mo de `{"object"=>…}`, inspect Ruby de blocs API
  #     Notion) → texte lisible extrait des fragments "plain_text" (déterministe);
  #     extraction vide → brut échappé en <pre> (rien n'est perdu). Le VRAI
  #     contenu Notion relève de la Phase 11 (notion_records, décision 11.1).
  #   Le compteur avant/après (chars source vs chars corps) est exposé au
  #   summary — le rapport de réconciliation juge la perte sur pièces.
  #
  # PERTES ACTÉES (lot B, volumes 2026-07-06) : knowledge_topic_revisions (1),
  # knowledge_topic_editors (1), knowledge_bookmarks (1), knowledge_comments (0)
  # — comptées par StructurelExtractor#unmaterialized, le dump les conserve.
  class KnowledgeImporter
    PROJECT_NAME = "Base de connaissances (archive)".freeze

    attr_reader :hub, :creator, :section_importer, :topic_importer

    def initialize(hub:, creator:)
      @hub = hub
      @creator = creator
    end

    def run(sections: [], topics: [])
      project = ensure_project!
      @section_importer = Knowledge::SectionImporter.new(hub: hub, creator: creator, project: project).tap { |i| i.run(sections) }
      @topic_importer   = Knowledge::TopicImporter.new(hub: hub, creator: creator, project: project).tap { |i| i.run(topics) }

      Rails.logger.info("[Legacy::KnowledgeImporter] #{summary}")
      summary
    end

    def summary
      {
        sections: section_importer&.report&.to_h,
        topics:   topic_importer&.report&.to_h,
        fidelity: topic_importer&.fidelity
      }
    end

    # Le projet d'archive n'a PAS de ligne legacy (c'est une destination
    # décidée, pas une donnée migrée) : idempotence par (hub, kind, nom).
    def ensure_project!
      project = hub.projects.find_by(kind: "circle", name: PROJECT_NAME) ||
                Project.create!(hub: hub, creator: creator, kind: "circle", name: PROJECT_NAME,
                                description: "Articles de l'ancienne base de connaissances (import legacy).")
      project.install_tool!(kind: "vault", creator: creator) unless project.tools.exists?(kind: "vault")
      project
    end
  end
end
