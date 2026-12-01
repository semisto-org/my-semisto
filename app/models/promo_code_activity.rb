# Academy (2026-10-07) — un code promo ACTIVÉ pour une activité (projet
# `kind: academy`). Table de jointure pure : le hub est celui du code.
class PromoCodeActivity < ApplicationRecord
  belongs_to :promo_code
  scope_regime :hub, via: :promo_code # ISC-204 — hub atteint via le code
  belongs_to :project

  validates :project_id, uniqueness: { scope: :promo_code_id }
end
