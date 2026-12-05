{
  promise,
  types,
  evalModule,
  ...
}@adios:

let
  mapMaybeJobList =
    {
      job',
      jobKey,
      pkgs,
      mkOverlay,
      terminationTimeout,
    }:
    let
      pkgs' = pkgs;
      normalize =
        {
          job,
          pkgs ? pkgs',
          specialArgs ? { },
          requiredSystemFeatures ? [ ],
        }:
        normalizeJob {
          inherit
            job
            jobKey
            pkgs
            specialArgs
            requiredSystemFeatures
            terminationTimeout
            ;
        };
    in
    if builtins.isList job' then
      map (
        element:
        normalize {
          inherit (element) job;
          pkgs =
            if element ? pkgs then
              element.pkgs.extend (mkOverlay element.pkgs.stdenv.hostPlatform.system)
            else
              pkgs;
          specialArgs = element.specialArgs or { };
          requiredSystemFeatures = element.requiredSystemFeatures or [ ];
        }
      ) job'
    else
      normalize { job = job'; };

  normalizeJob =
    {
      job,
      jobKey,
      pkgs,
      requiredSystemFeatures,
      specialArgs,
      terminationTimeout,
    }:
    evalModule {
      inherit (pkgs) lib;
      module =
        (adios.eval (
          adios.lib.inject [
            (import ./. adios)
            {
              modules.job.modules = {
                nixpkgs.options.pkgs.default = pkgs;
                jobInputs.options = {
                  jobKey.default = jobKey;
                  requiredSystemFeatures.default = requiredSystemFeatures;
                  terminationTimeout.default = terminationTimeout;
                };
              };
            }
          ]
        )).modules.job;
      specialArgs = specialArgs // {
        inherit pkgs;
      };
      args = job;
    };
in

{
  inputs = {
    nixpkgs.from = { self }: self.nixpkgs;
    workflowInputs.from = { self }: self.workflowInputs;
  };

  options = {
    name = {
      type = types.string;
      description = "Name of the workflow.";
    };
    default = {
      type = types.either types.string (types.listOf types.string);
      description = "Default job(s) to run for this workflow.";
    };
    nixpkgs = {
      type = types.any;
      description = "Nix expression that evaluates to nixpkgs. Defaults to `<nixpkgs>`.";
    };
    jobs = {
      type = types.attrsOf (
        types.nullOr (
          types.new {
            name = "job";
            verify = _: true;
          }
        )
      );
      description = ''
        Jobs in the workflow.
        See the [submodule documentation](#job).
      '';
    };
  };

  modules = {
    nixpkgs = import ./nixpkgs.nix adios;
    workflowInputs = import ./workflowInputs.nix adios;
  };

  result = promise (
    { inputs, options }:
    let
      inherit (builtins) isString mapAttrs;
      inherit (inputs.nixpkgs.pkgs.lib) filterAttrs;
    in
    options
    // {
      default =
        if options ? default then
          if isString options.default then [ options.default ] else options.default
        else
          null;
      jobs = filterAttrs (_: value: value != null) (
        mapAttrs (
          jobKey: job':
          mapMaybeJobList {
            inherit (inputs.nixpkgs) pkgs;
            inherit (inputs.workflowInputs) mkOverlay terminationTimeout;
            inherit job' jobKey;
          }
        ) options.jobs
      );
    }
  );

  meta.description = ''
    A workflow is the main definition of your `now` commands.
    It allows you to specify multiple scripts (jobs) in a single
    source of truth via Nix.
  '';
}
