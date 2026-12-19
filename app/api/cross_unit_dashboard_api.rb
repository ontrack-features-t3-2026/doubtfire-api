require 'grape'

class CrossUnitDashboardApi < Grape::API
  helpers AuthenticationHelpers
  helpers AuthorisationHelpers

  before do
    authenticated?
  end

  desc "Fetches the current student's cross-unit dashboard projects"
  params do
    optional :include_inactive, type: Boolean, default: false
  end
  get '/dashboard/projects' do
    projects = Project.eager_load(:unit, :user)
                      .for_user(current_user, params[:include_inactive])

    present projects,
            with: Entities::CrossUnitDashboardProjectEntity,
            user: current_user,
            my_role: Role.student,
            in_project: true
  end
end
