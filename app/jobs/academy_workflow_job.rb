# 2026-10-28 — le passage du moteur des workflows Academy : chaque quart
# d'heure, chaque session lancée recale ses échéances et fait ce qui est dû
# (`Academio::WorkflowRunner`).
class AcademyWorkflowJob < ApplicationJob
  queue_as :default

  def perform
    Academio::WorkflowRunner.tick!
  end
end
