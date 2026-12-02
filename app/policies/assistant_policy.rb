# L'assistant est réservé aux administrateurs. Ses outils gardent en plus les droits de chaque rôle.
class AssistantPolicy < ApplicationPolicy
  def show?
    user&.admin?
  end

  def create?
    show?
  end
end
