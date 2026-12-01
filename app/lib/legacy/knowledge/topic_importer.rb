module Legacy
  module Knowledge
    # Knowledge — `knowledge_topic` → `Document` du projet « Base de
    # connaissances (archive) » (dans le dossier de sa section, sinon à la
    # racine du vault).
    #
    # CORPS (fidélité M3, compteur avant/après exposé via #fidelity) :
    #   • HTML de l'app legacy → body ActionText DIRECT (aucune transformation ;
    #     les éventuelles images inline ne sont pas réécrites — C1) ;
    #   • dump Notion (`{"object"=>…}`, inspect Ruby des blocs API) → extraction
    #     déterministe des fragments "plain_text" → un <p> par fragment ;
    #     extraction vide → brut échappé en <pre> (aucune perte silencieuse).
    #   + pied de métadonnées factuel : auteur, statut, source, étiquettes.
    #
    # Colonnes legacy consommées :
    #   title       → titre du Recording
    #   content     → corps (cf. ci-dessus)
    #   section_id  → dossier (via LegacyRef, FK optionnelle — absente → racine ;
    #                 pas encore importée → non résolue + différée, healing)
    #   author_name / status / source_url / tags → pied de métadonnées
    #   created_at/updated_at → posés sur le recordable à la création
    #
    # NON MAPPÉES (rapport de PR) : created_by_id (l'auteur est consigné en
    # clair via author_name), pinned (pas d'épinglage de Document cible),
    # reading_time_minutes (dérivable), notion_* (panier Phase 11).
    class TopicImporter < Legacy::Importer
      NOTION_DUMP_PREFIX = '{"object"'.freeze
      NOTION_PLAIN_TEXT = /"plain_text"\s*=>\s*"((?:[^"\\]|\\.)*)"/m

      def initialize(hub:, creator:, project:)
        @hub = hub
        @creator = creator
        @project = project
        @fidelity = { source_chars: 0, body_chars: 0, html_topics: 0, notion_dumps: 0, notion_dumps_unreadable: 0 }
        super()
      end

      # Compteur M3 du run (documents CRÉÉS ce run — un rejeu pur n'ajoute rien).
      attr_reader :fidelity

      def legacy_table = "knowledge_topics"
      def target_class = Document

      private

      attr_reader :hub, :creator, :project

      def attributes(_row) = {}

      def build_record(_attrs, row)
        parent = parent_folder(row)
        return nil if parent == :unresolved

        Recording.compose!(
          bucket: project, creator: creator, parent: parent,
          recordable: Document.new(body: body_html(row), **timestamp_attributes(row)),
          title: row[:title].presence || "(Sans titre)"
        ).recordable
      end

      # Dossier de la section, racine du vault si sans section, :unresolved
      # (création différée, healing) si la section n'est pas encore importée.
      def parent_folder(row)
        return vault_root if row[:section_id].blank?
        folder = resolve!(row, fk_column: "section_id", legacy_table: "knowledge_sections", legacy_id: row[:section_id])
        folder ? folder.recording : :unresolved
      end

      def vault_root = project.tools.find_by(kind: "vault").root_recording

      def body_html(row)
        content = row[:content].to_s
        @fidelity[:source_chars] += content.length

        body =
          if content.lstrip.start_with?(NOTION_DUMP_PREFIX)
            @fidelity[:notion_dumps] += 1
            notion_body(content)
          else
            @fidelity[:html_topics] += 1
            content
          end

        html = body + metadata_footer(row)
        @fidelity[:body_chars] += html.length
        html
      end

      # Fragments "plain_text" du dump (échappements inspect décodés) → un <p>
      # par fragment. Aucun fragment → brut échappé (lisibilité sacrifiée,
      # fidélité conservée), compté à part.
      def notion_body(raw)
        fragments = raw.scan(NOTION_PLAIN_TEXT)
                       .map { |(s)| s.gsub(/\\(.)/) { { "n" => "\n", "t" => "\t" }.fetch($1, $1) } }
                       .map(&:strip).reject(&:blank?)
        if fragments.empty?
          @fidelity[:notion_dumps_unreadable] += 1
          return "<pre>#{Flatten.h(raw)}</pre>"
        end
        "<p><em>Texte extrait d'un import Notion (mise en forme d'origine : Phase 11).</em></p>" +
          fragments.map { |f| "<p>#{Flatten.h(f)}</p>" }.join
      end

      def metadata_footer(row)
        tags = row[:tags]
        tags = (JSON.parse(tags) rescue []) if tags.is_a?(String)
        Flatten.line("Auteur", row[:author_name]) +
          Flatten.line("Statut legacy", row[:status]) +
          Flatten.line("Source", row[:source_url]) +
          Flatten.line("Étiquettes", Array(tags).join(", "))
      end
    end
  end
end
