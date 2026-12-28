{-# LANGUAGE RankNTypes #-}

-- A GHC source plugin that adds line-trace calls to the student's Main.hs.
-- It changes the parsed program before GHC renames and type checks it, and the
-- student's code keeps its places, so errors and the world calls' lines still
-- match the student's file. The calls are in the WorldsTrace package.
--
-- bin/build-program.sh passes the lines to leave alone, if any, as the
-- plugin's options, such as -fplugin-opt=WorldsPlugin:values=12,15.
module WorldsPlugin (plugin) where

import Data.Data (Data, Typeable, cast, gmapT)
import Data.List (stripPrefix)
import qualified Data.Set as Set
import GHC.Data.Bag (bagToList)
import GHC.Hs
import GHC.Plugins hiding ((<>))

plugin :: Plugin
plugin =
  defaultPlugin
    { parsedResultAction = \options summary result ->
        pure $
          if moduleNameString (ms_mod_name summary) == "Main"
            then instrumentResult (skipped options) result
            else result,
      pluginRecompile = purePlugin
    }

-- The lines where the build leaves out the values ("values=12,15"), or every call ("all=12").
data Skip = Skip {skipValues :: Set.Set Int, skipAll :: Set.Set Int}

skipped :: [CommandLineOption] -> Skip
skipped options = Skip (linesFor "values=") (linesFor "all=")
  where
    linesFor prefix = Set.fromList [read n | option <- options, Just rest <- [stripPrefix prefix option], n <- splitOn rest, not (null n)]
    splitOn s = case break (== ',') s of
      (n, []) -> [n]
      (n, _ : rest) -> n : splitOn rest

skipsValues :: Skip -> Int -> Bool
skipsValues skip line = line `Set.member` skipValues skip || line `Set.member` skipAll skip

skipsLine :: Skip -> Int -> Bool
skipsLine skip line = line `Set.member` skipAll skip

instrumentResult :: Skip -> ParsedResult -> ParsedResult
instrumentResult skip result =
  result {parsedResultModule = parsed {hpm_module = fmap (instrument skip) (hpm_module parsed)}}
  where
    parsed = parsedResultModule result

instrument :: Skip -> HsModule GhcPs -> HsModule GhcPs
instrument skip m = withBindings (everywhere (mkT (expression skip) `extT` clause skip) m {hsmodImports = noLocA traceImport : hsmodImports m})
  where
    traceImport = (simpleImportDecl (mkModuleName "WorldsTrace")) {ideclQualified = QualifiedPre}
    -- A binding with no parameters, such as main, sends its line when it runs.
    -- In a do block, the let statement sends its own line and the values it sets.
    withBindings = everywhereBut (mkQ False isLetStatement) (mkT (binding skip))

isLetStatement :: StmtLR GhcPs GhcPs (LHsExpr GhcPs) -> Bool
isLetStatement LetStmt {} = True
isLetStatement _ = False

trace :: String -> RdrName
trace = mkRdrQual (mkModuleName "WorldsTrace") . mkVarOcc

lineOf :: GenLocated (SrcSpanAnn' a) e -> Int
lineOf located = case locA (getLoc located) of
  RealSrcSpan s _ -> srcSpanStartLine s
  _ -> 0

intLit :: Int -> LHsExpr GhcPs
intLit = nlHsIntLit . fromIntegral

-- WorldsTrace.value "x" x, for each name a pattern binds.
values :: Skip -> Int -> [RdrName] -> [LHsExpr GhcPs]
values skip line names
  | skipsValues skip line = []
  | otherwise = [nlHsApps (trace "value") [nlHsLit (mkHsString (occNameString (rdrNameOcc name))), nlHsVar name] | name <- names]

binders :: LPat GhcPs -> [RdrName]
binders = collectPatBinders CollNoDictBinders

-- Wraps a right-hand side as WorldsTrace.enter announced clauseLine [values] (body).
-- An IO action sends the announced line, if it isn't 0, and the values each time
-- it runs. Any other value sends them when Haskell first computes it.
enter :: Skip -> Bool -> Int -> [LHsExpr GhcPs] -> LHsExpr GhcPs -> LHsExpr GhcPs
enter skip announce clauseLine vals body@(L l _)
  | null vals && announced == 0 = body
  | otherwise = L l (unLoc (nlHsApps (trace "enter") [intLit announced, intLit clauseLine, nlList vals, nlHsPar body]))
  where
    announced = if announce && not (skipsLine skip (lineOf body)) then lineOf body else 0

-- A function clause with parameters sends its line and its parameters.
clause :: Skip -> Match GhcPs (LHsExpr GhcPs) -> Match GhcPs (LHsExpr GhcPs)
clause skip m@Match {m_ctxt = FunRhs {}, m_pats = pats@(_ : _)} =
  m {m_grhss = mapBodies (enter skip True line (values skip line (concatMap binders pats))) (m_grhss m)}
  where
    line = minimum (map lineOf pats)
clause _ m = m

binding :: Skip -> HsBindLR GhcPs GhcPs -> HsBindLR GhcPs GhcPs
binding skip b@FunBind {fun_matches = mg@MG {mg_alts = L l matches}}
  | all (null . m_pats . unLoc) matches =
      b {fun_matches = mg {mg_alts = L l (map (fmap (\m -> m {m_grhss = mapBodies (\body -> enter skip True (lineOf body) [] body) (m_grhss m)})) matches)}}
binding _ b = b

mapBodies :: (LHsExpr GhcPs -> LHsExpr GhcPs) -> GRHSs GhcPs (LHsExpr GhcPs) -> GRHSs GhcPs (LHsExpr GhcPs)
mapBodies f grhss = grhss {grhssGRHSs = map (fmap (\(GRHS x guards body) -> GRHS x guards (f body))) (grhssGRHSs grhss)}

-- Case alternatives, lambdas and if branches send their line when it isn't the
-- line of the case, lambda or if itself, and the names their patterns bind.
alternatives :: Skip -> Int -> MatchGroup GhcPs (LHsExpr GhcPs) -> MatchGroup GhcPs (LHsExpr GhcPs)
alternatives skip line mg@MG {mg_alts = L l matches} = mg {mg_alts = L l (map (fmap alternative) matches)}
  where
    alternative m =
      let patternLine = if null (m_pats m) then line else minimum (map lineOf (m_pats m))
          vals = values skip patternLine (concatMap binders (m_pats m))
       in m {m_grhss = mapBodies (\body -> enter skip (lineOf body /= line) patternLine vals body) (m_grhss m)}

expression :: Skip -> LHsExpr GhcPs -> LHsExpr GhcPs
expression skip e@(L l expr) = case expr of
  HsDo x flavour@(DoExpr _) (L ls stmts) -> L l (HsDo x flavour (L ls (doStatements skip (lineOf e) stmts)))
  HsCase x scrutinee mg -> L l (HsCase x scrutinee (alternatives skip (lineOf e) mg))
  HsLamCase x variant mg -> L l (HsLamCase x variant (alternatives skip (lineOf e) mg))
  HsLam x mg -> L l (HsLam x (alternatives skip (lineOf e) mg))
  HsIf x condition yes no -> L l (HsIf x condition (branch yes) (branch no))
  _ -> e
  where
    branch b = enter skip (lineOf b /= lineOf e) (lineOf b) [] b

-- Puts WorldsTrace.line N before each statement, and WorldsTrace.vars N [values]
-- after a statement that binds names. The first statement on the do's own line
-- has already been announced by the code around the do.
doStatements :: Skip -> Int -> [ExprLStmt GhcPs] -> [ExprLStmt GhcPs]
doStatements skip doLine stmts = concat (zipWith statement [0 :: Int ..] stmts)
  where
    statement i s@(L l stmt) =
      let line = lineOf s
          announce = [call l line "line" [] | not (skipsLine skip line), i > 0 || line /= doLine]
          -- Each binding in a let names the line it is on.
          bound = case stmt of
            BindStmt _ pat _ -> [(l, binders pat)]
            LetStmt _ (HsValBinds _ (ValBinds _ binds _)) -> [(lb, letNames b) | L lb b <- bagToList binds]
            _ -> []
          after =
            [ call lb (lineOf (L lb ())) "vars" [nlList vals]
              | (lb, names) <- bound,
                let vals = values skip (lineOf (L lb ())) names,
                not (null vals)
            ]
       in announce ++ [s] ++ after
      where
        call loc n f args = L loc (BodyStmt noExtField (nlHsApps (trace f) (intLit n : args)) noExtField noExtField)
    letNames FunBind {fun_id = L _ name, fun_matches = MG {mg_alts = L _ matches}}
      | all (null . m_pats . unLoc) matches = [name]
    letNames PatBind {pat_lhs = pat} = binders pat
    letNames _ = []

everywhere :: (forall a. Data a => a -> a) -> (forall a. Data a => a -> a)
everywhere f = f . gmapT (everywhere f)

-- Like everywhere, but leaves alone any part where stop is true, and changes it from the top down.
everywhereBut :: (forall a. Data a => a -> Bool) -> (forall a. Data a => a -> a) -> (forall a. Data a => a -> a)
everywhereBut stop f x
  | stop x = x
  | otherwise = gmapT (everywhereBut stop f) (f x)

mkT :: (Typeable a, Typeable b) => (b -> b) -> a -> a
mkT f = maybe id id (cast f)

extT :: (Typeable a, Typeable b) => (a -> a) -> (b -> b) -> a -> a
extT def ext = maybe def id (cast ext)

mkQ :: (Typeable a, Typeable b) => r -> (b -> r) -> a -> r
mkQ def q a = maybe def q (cast a)
