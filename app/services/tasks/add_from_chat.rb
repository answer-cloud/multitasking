# frozen_string_literal: true

module Tasks
  # Puts a task on a list because somebody asked an assistant to: "add that to
  # my list", said to Claude or ChatGPT through the connector. See
  # McpController.
  #
  # The person is whoever the access token belongs to, and a token belongs to a
  # person, not a team. So the team is the one they name, or their only one, or
  # the one they last had open. From there it is the inbox's rules: an
  # `assignee` puts it on a colleague's list (or, for an admin, an invited
  # person's), and a `project` files it under one the person can see. A name
  # that picks out nothing is refused with what there is to pick from, written
  # for the assistant to read and try again.
  #
  # Every call is a new task. There is no session id to fold a second ask into,
  # and asking twice is how somebody says it twice.
  class AddFromChat < ApplicationService
    def initialize(user:, source:, title: nil, notes: nil, url: nil, assignee: nil, project: nil, team: nil)
      @user = user
      @source = source
      @title = title.to_s.squish.first(Task::TITLE_LIMIT)
      @notes = notes.presence&.to_s&.first(10_000)
      @url = url.presence&.to_s
      @assignee_name = assignee.to_s.squish
      @project_name = project.to_s.squish
      @team_name = team.to_s.squish
    end

    def call
      @membership = membership
      return failure(@error) if @error

      @team = @membership.team
      owner = assignee
      return failure(@error) if @error

      project = named_project
      return failure(@error) if @error

      task = @team.tasks.new(title: @title, notes: @notes, url: @url, source: @source, project: project,
                             created_by: @user, **owner)
      return failure_from(task) unless task.save

      task.broadcast_arrival
      success(task)
    end

    private

    def memberships = @user.memberships.includes(:team).order(:created_at)

    def membership
      all = memberships.to_a
      return refuse("#{@user.name} is not on a team yet, so there is no list to add to.") if all.empty?
      return all.find { |membership| named?(membership.team) } || unknown_team(all) if @team_name.present?

      all.find { |membership| membership.team_id == @user.last_team_id } || all.first
    end

    def named?(team) = team.name.squish.casecmp?(@team_name)

    def unknown_team(all)
      refuse("#{@user.name} is not on a team called “#{@team_name.first(100)}”. Their teams are: #{all.map { |membership| membership.team.name }.to_sentence}.")
    end

    # Whose list: the person named, found through the team, or the asker's own.
    def assignee
      return { assignee: @user } if @assignee_name.empty? || @assignee_name.casecmp?("me")

      person = @team.memberships.named(@assignee_name)&.user
      return { assignee: person } if person

      invitation = invitations.named(@assignee_name)
      return { invitation: invitation } if invitation

      refuse("Nobody on #{@team.name} is called “#{@assignee_name.first(100)}”. The team is: #{roster.to_sentence}.")
    end

    # Who a task can be given to, for the assistant that named nobody real.
    def roster
      @team.memberships.ordered.includes(:user).map { |membership| membership.user.name } +
        invitations.unaccepted.order(:email).map { |invitation| "#{invitation.email} (invited)" }
    end

    # All of the team's invitations for an admin, none for anybody else — what
    # TeamInvitationPolicy::Scope says, for a request with nobody signed in.
    def invitations = @membership.admin_or_above? ? @team.invitations : @team.invitations.none

    # Only a project the asker could open, so a task cannot be filed under one
    # they cannot see, nor its name be learned by trying.
    def named_project
      return if @project_name.empty?

      projects = @team.projects.visible_to(@membership)
      projects.named(@project_name) ||
        refuse("#{@team.name} has no project called “#{@project_name.first(100)}”. Its projects are: #{projects.order(:name).pluck(:name).to_sentence.presence || "none yet"}.")
    end

    def refuse(message)
      @error = message
      nil
    end
  end
end
