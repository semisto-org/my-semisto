# Retiré le 2026-12-15 avec le Terranova Builder ; ne sert plus qu'à la purge
# (cf. `BuilderRequest`).
class BuilderRequestTag < ApplicationRecord
  belongs_to :builder_request
  belongs_to :tag
end
