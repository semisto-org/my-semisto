# Food Forest Heroes, étape 8 — l'e-mail du lundi : le fil de la semaine et le
# défi du mois, aux Heroes qui portent une mission (et ne l'ont pas coupé
# depuis « Mon parcours »). Rien ne part quand la semaine a été calme.
class HeroesWeeklyJob < ApplicationJob
  queue_as :default

  def perform(on: Date.current)
    members = Member.where(id: MissionAssignment.active.select(:member_id), heroes_weekly_email: true)
    sent = members.find_each.count do |member|
      hub_ids = Mission.hub_ids_for(member)
      next false if hub_ids.empty? || HeroesWeek.new(hub_ids, on: on).items.empty?
      MissionMailer.weekly(member, on: on).deliver_later
      true
    end
    Rails.logger.info("[missions:lundi] #{on} : #{sent} e-mail(s)")
    sent
  end
end
