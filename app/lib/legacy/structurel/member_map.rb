module Legacy
  module Structurel
    # Charge le MEMBER-MAP structurel validé (Reference/StructurelMemberMap.yml) :
    # arbitre les `actions.assignee_name` ambigus (homonymes / comptes multiples)
    # vers le Member cible par EMAIL. Chemin surchargeable par l'env
    # `STRUCTUREL_MEMBER_MAP`. Fichier absent → map VIDE : l'import retombe sur le
    # rapprochement par nom (comportement texte inchangé — jamais bloquant).
    #
    # Retour : Hash { slug_paramétré => email }, ex. « michael » =>
    # « m.brasseur@exemple.org ». Les clés du fichier (valeurs `assignee_name`
    # legacy) sont paramétrées ici, une fois, pour un lookup déterministe.
    module MemberMap
      DEFAULT_PATH = "Reference/StructurelMemberMap.yml".freeze
      ENV_KEY = "STRUCTUREL_MEMBER_MAP".freeze

      module_function

      def path
        ENV[ENV_KEY].presence || Rails.root.join(DEFAULT_PATH).to_s
      end

      def load(from = path)
        return {} unless from && File.exist?(from)

        (YAML.safe_load_file(from) || {}).each_with_object({}) do |(name, email), acc|
          acc[name.to_s.parameterize] = email.to_s if email.present?
        end
      end
    end
  end
end
