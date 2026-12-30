# Configures where Nova loads her skills (markdown defs) from: a GitHub repo.
# hub_id NULL = a global repo every hub inherits; a hub row adds/overrides for that hub.
# Configured in Adminland (ISC-34). Graceful: no rows → Nova runs with her base persona.
class NovaSkillRepo < ApplicationRecord
  belongs_to :hub, optional: true
  scope_regime :hub, optional: true # ISC-204 — hub_id NULL = repo global hérité par tous les hubs

  # Un dépôt GitHub public, sous la forme https://github.com/organisation/depot :
  # c'est tout ce que Nova sait charger, et ce qui part ensuite dans un appel
  # sortant (jamais une adresse libre).
  REPO_URL_FORMAT = %r{\Ahttps://github\.com/[\w.-]+/[\w.-]+/?\z}

  # L'adresse se range sans espaces autour : le doublon et la valeur stockée
  # parlent ainsi de la même chaîne.
  before_validation { self.repo_url = repo_url.strip if repo_url.is_a?(String) }

  validates :repo_url, presence: true
  validate :repo_url_github, if: -> { repo_url.present? }
  validate :repo_unique_in_scope, if: -> { repo_url.present? }

  scope :enabled, -> { where(enabled: true) }

  # Global repos + the hub's own repos (hub overrides come last so they win on merge).
  scope :for_hub, ->(hub) { enabled.where(hub_id: [ nil, hub&.id ]).order(Arel.sql("hub_id NULLS FIRST")) }

  private

  def repo_url_github
    return if repo_url.to_s.strip.match?(REPO_URL_FORMAT)

    errors.add(:base, "Indique l'adresse GitHub du dépôt, sous la forme https://github.com/organisation/depot.")
  end

  # Le même dépôt, une seule fois par étage (le réseau, ou un hub donné).
  def repo_unique_in_scope
    key = repo_url.to_s.strip.delete_suffix("/").downcase
    duplicate = NovaSkillRepo.where(hub_id: hub_id).where.not(id: id)
                           .where("LOWER(RTRIM(repo_url, '/')) = ?", key).exists?
    errors.add(:base, "Ce dépôt est déjà enregistré.") if duplicate
  end
end
