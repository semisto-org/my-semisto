# Retiré le 2026-12-15 avec le Terranova Builder ; ne sert plus qu'à la purge
# (cf. `BuilderRequest`).
class BuilderVote < ApplicationRecord
  belongs_to :builder_request
  belongs_to :user
end
