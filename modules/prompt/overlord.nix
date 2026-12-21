{
  chimera.prompt.overlord.homeManager.programs.starship.settings = {
    format = "$all";
    character = {
      success_symbol = "[➜](bold green)";
      error_symbol = "[➜](maroon)";
    };
    shell.disabled = false;
    jobs.disabled = true; # TODO atuin creates a job during the prompt closure and the symbol_threshold option is bugged
    # Jujutsu - https://github.com/jj-vcs/jj/wiki/Starship
    git_branch.disabled = true;
    git_commit.disabled = true;
    git_state.disabled = true;
    git_metrics.disabled = true;
    git_status.disabled = true;
  };
}
