-- Declarations for the reputation-test mod (not shipped).

global record ReputationTestHook
  record ScriptRef
    fileName : string
  end

  -- What town.gs.lua and the other game script resources return from data().
  record GameScriptDesc
    updateScript : ScriptRef
    handleEventScript : ScriptRef
  end

  runFn : function(captureParams : any)
end

-- Saved state of commands.script: the native write waiting to be read back, if any.
global record ReputationTestState
  record ReadBack
    town : integer
    score : number
    reads : integer
    nextMs : integer
  end

  record Request
    town : string
    amount : number
    score : number
  end

  readBack : ReadBack
end
