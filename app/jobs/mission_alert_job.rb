# 2026-11-04 — FOOD FOREST HEROES, étape 9 : une mission s'ouvre, les membres
# qui l'ont demandé dans « Mon positionnement » (ses chantiers, alertes
# activées) reçoivent un e-mail. Une mission n'est annoncée qu'une fois.
class MissionAlertJob < ApplicationJob
  queue_as :default

  def perform(mission_id)
    mission = Mission.find_by(id: mission_id)
    return unless mission&.open? && mission.alerted_at.nil?
    mission.update_column(:alerted_at, Time.current)
    Member.where(hero_alerts: true).where.not(id: mission.created_by_id).find_each do |member|
      next unless HeroProfile.new(member).wants?(mission)
      next unless Mission.hub_ids_for(member).include?(mission.hub_id)
      MissionMailer.new_mission(mission, member).deliver_later
    end
  end
end
