# Déclare et introspecte le RÉGIME DE SCOPE d'un modèle (ISC-204, couche H).
#
# Terranova connaît trois régimes de scope first-class, enforced au niveau
# modèle+DB (jamais seulement au contrôleur — l'API polymorphe `/api/v1` passe
# par les modèles, pas par les contrôleurs web ; leçon « spine invariants need
# model-level enforcement ») :
#
#   :hub    — donnée hub-scopée (Projecto, Administratio, Contacto, Conceptio…).
#             Rattachée à un `Hub` résoluble ; refuse la création sans hub.
#   :global — donnée partagée cross-hub (Planto, superadmin, identité `User`).
#             N'a PAS de colonne `hub_id` ; en refuse une si le schéma en porte.
#   :member — donnée member-scopée cross-hub (My Semisto — `Current.member`).
#             L'enforcement complet arrive avec `Member` (phase 5.3).
#
# Déclaration (à placer APRÈS le `belongs_to :hub` le cas échéant) :
#
#   scope_regime :hub                 # hub requis (validation belongs_to + DB NOT NULL)
#   scope_regime :hub, via: :bucket   # hub atteint via une association (racine de spine)
#   scope_regime :hub, optional: true # hub-scopé mais `hub_id` nullable par design
#   scope_regime :global              # aucun hub — refusé si une colonne hub_id existe
#   scope_regime :member              # member-scopé (My Semisto)
#
# Introspection (pour le gate CI de complétude, phase 5.5, et l'API) :
#
#   Project.scope_regime        # => :hub
#   Recording.scope_regime_via  # => :bucket
#   User.global_scoped?         # => true
#
# Les RECORDABLES (Message, Todo, Card…) n'ont pas à redéclarer de régime : ils
# héritent le scope de leur `Recording` via le bucket-projet (la spine est
# écrite une fois, héritée). De même, les annexes (Boost, Read, Session…)
# héritent le scope de leur propriétaire. `scope_regime` renvoie `nil` pour un
# modèle non déclaré — c'est le signal, pour le gate 5.5, qu'il s'agit soit d'un
# recordable/annexe hérité, soit d'une ressource à classer explicitement.
module Scoped
  extend ActiveSupport::Concern

  REGIMES = %i[hub global member].freeze

  included do
    class_attribute :scope_regime_config, instance_accessor: false, default: nil
  end

  class_methods do
    # Avec un argument : déclare le régime. Sans argument : le renvoie.
    def scope_regime(regime = nil, via: nil, optional: false)
      return scope_regime_config && scope_regime_config[:regime] if regime.nil?

      unless REGIMES.include?(regime)
        raise ArgumentError, "régime de scope inconnu : #{regime.inspect} (attendu : #{REGIMES.join(', ')})"
      end

      self.scope_regime_config = { regime: regime, via: via, optional: optional }

      # Un modèle global ne doit JAMAIS porter de hub — enforced au niveau modèle
      # pour que le chemin d'écriture de l'API polymorphe ne puisse pas glisser un
      # hub_id sur une ligne globale (ISC-204, sens « global avec hub_id refusé »).
      validate :must_not_be_hub_scoped if regime == :global

      regime
    end

    def scope_regime_via = scope_regime_config && scope_regime_config[:via]
    def scope_regime_optional? = !!(scope_regime_config && scope_regime_config[:optional])

    def hub_scoped?    = scope_regime == :hub
    def global_scoped? = scope_regime == :global
    def member_scoped? = scope_regime == :member
  end

  private

  def must_not_be_hub_scoped
    return unless self.class.column_names.include?("hub_id")
    return if self[:hub_id].blank?

    errors.add(:hub_id, I18n.t("errors.scoped.global_has_hub", default: "un modèle global ne peut pas être rattaché à un hub"))
  end
end
