# L'assistant est ouvert à toute personne connectée : ce sont ses outils qui portent les droits de chacun.
class AssistantPolicy < ApplicationPolicy
  def show?
    user.present?
  end

  def create?
    show?
  end
end
