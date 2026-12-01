module MySemisto
  # 2026-10-28 (Michael) — LES RESSOURCES PARTAGÉES de l'Espace formateur : modèle
  # PowerPoint, logos, charte… Aucun modèle neuf : c'est un DOSSIER des Docs et
  # fichiers du projet « maison » du pôle Academy (`Pole#projet_maison`, celui que
  # la lentille Academy montre dans « Documents »), marqué `shared_with_trainers`.
  # L'équipe y glisse ses fichiers comme partout ailleurs ; les formateur·rices
  # les lisent depuis le portail, sans compte ni accès au projet.
  #
  # Le dossier naît à la première visite de « Documents » dans la lentille par
  # quelqu'un qui peut y écrire (`ensure!`) : l'équipe le trouve là où elle range
  # déjà ses documents.
  class TrainerResources
    Item = Data.define(:recording, :folder)

    def self.folder_for(hub) = new(hub).folder

    def initialize(hub)
      @hub = hub
    end

    # Le recording du dossier partagé, ou nil.
    def folder
      return nil unless (root = root_vault)

      root.children.active
          .where(recordable_type: "Vault", recordable_id: Vault.where(shared_with_trainers: true).select(:id))
          .order(:id).first
    end

    # Crée le dossier s'il manque. `creator` : la personne qui ouvre la lentille.
    def ensure!(creator:)
      return nil unless (root = root_vault)

      folder || Recording.compose!(
        bucket: root.bucket, creator: creator, parent: root,
        recordable: Vault.new(shared_with_trainers: true),
        title: I18n.t("my_semisto.trainer.resources.folder_name")
      )
    end

    # Les fichiers et liens du dossier ET de ses sous-dossiers (un niveau suffit à
    # ranger « Logos » à part du reste), dans l'ordre du coffre. `folder` vaut nil
    # pour ce qui est posé à la racine du dossier partagé.
    def items
      return [] unless (shared = folder)

      direct = files_in(shared).map { |r| Item.new(recording: r, folder: nil) }
      nested = shared.children.active.where(recordable_type: "Vault").order(:position, :id).flat_map do |sub|
        files_in(sub).map { |r| Item.new(recording: r, folder: sub) }
      end
      direct + nested
    end

    # Le fichier `id` s'il appartient au dossier partagé (ou à un sous-dossier).
    def find_upload(id)
      items.map(&:recording).find { |r| r.id == id.to_i && r.recordable_type == "Upload" }
    end

    private

    def files_in(vault_recording)
      vault_recording.children.active
                     .where(recordable_type: %w[Upload CloudLink])
                     .order(:position, :id)
                     .preload(:recordable)
                     .to_a
    end

    def root_vault
      project = @hub&.poles&.find_by(canonical_key: "academy")&.projet_maison
      tool = project&.tools&.visible&.where(kind: "vault")&.ordered&.first
      return nil unless tool&.root_recording_id

      Recording.active.find_by(id: tool.root_recording_id, recordable_type: "Vault")
    end
  end
end
