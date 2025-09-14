module Geometry where

import Constants
import Grid
import Requests

import Control.Applicative ((<*>))
import Data.Functor ((<$>))

-- Using Relude's safe indexing operator (!!?)

type Angle = Double
type SolidAngle = (Angle, Angle)
type Sphere = SolidAngle -> Point
type Metric = Point -> Point -> Double
type MapMetric = Coordinate -> Coordinate -> IO Double
type Vector3 = (Double, Double, Double)
type MetricDerivative = Point -> Point -> Vector3
type SphereJacobian = Double -> IO SolidAngle -> IO Vector3

sphere :: Double -> Sphere
sphere radius (theta, phi)
  | isNaN radius || isNaN theta || isNaN phi = (0, 0, 0)
  | otherwise =
      (radius * cos theta * sin phi, radius * sin theta * sin phi, radius * cos phi)

corners :: GridSchema -> MapMetric -> GridEntry (IO Point) -> [(Coordinate, IO Sphere)]
corners schema@((cx, cy), w, h, nw, nh) dt entry =
  [ topPoint
  , bottomPoint
  , leftPoint
  , rightPoint
  ]
 where
  sampler :: Intersection -> Coordinate
  sampler = sample schema

  entryCoord :: Coordinate
  entryCoord = (sampler . fst) entry

  topCoord :: Coordinate
  topCoord = (cx, cy - h / 2)

  topPoint :: (Coordinate, IO Sphere)
  topPoint = (topCoord, dt topCoord entryCoord <&> sphere)

  bottomCoord :: Coordinate
  bottomCoord = (cx, cy + h / 2)

  bottomPoint :: (Coordinate, IO Sphere)
  bottomPoint = (bottomCoord, dt bottomCoord entryCoord <&> sphere)

  leftCoord :: Coordinate
  leftCoord = (cx - w / 2, cy)

  leftPoint :: (Coordinate, IO Sphere)
  leftPoint = (leftCoord, dt leftCoord entryCoord <&> sphere)

  rightCoord :: Coordinate
  rightCoord = (cx + w / 2, cy)

  rightPoint :: (Coordinate, IO Sphere)
  rightPoint = (rightCoord, dt rightCoord entryCoord <&> sphere)

cost :: MapMetric -> Metric -> [SolidAngle] -> [(Coordinate, IO Sphere)] -> IO Double
cost dt ds config constraints =
  fmap sum . sequence $
    concatMap
      ( \i ->
          map
            ( \j ->
                case (point i, point j) of
                  (Just p, Just q) -> case (coord i, coord j) of
                    (Just pc, Just qc) -> do
                      p1 <- p
                      q1 <- q
                      time <- dt pc qc
                      let d = time - ds p1 q1
                      return (d * d)
                    _ -> return 0
                  _ -> return 0
            )
            [0 .. i - 1]
      )
      [1 .. length constraints]
 where
  point :: Int -> Maybe (IO Point)
  point i = case constraints !!? i of
    Just (_, surface) -> case config !!? i of
      Just solidAngle -> Just (surface <*> return solidAngle)
      _ -> Nothing
    _ -> Nothing

  coord :: Int -> Maybe Coordinate
  coord i = case constraints !!? i of
    Just (coords, _) -> Just coords
    _ -> Nothing

dot3 :: Vector3 -> Vector3 -> Double
dot3 (x1, y1, z1) (x2, y2, z2) = x1 * x2 + y1 * y2 + z1 * z2

mag :: Vector3 -> Double
mag (x, y, z)
  | isNaN x || isNaN y || isNaN z = 0
  | otherwise = sqrt (x ^ 2 + y ^ 2 + z ^ 2)

magDeriv :: Vector3 -> Vector3
magDeriv (x, y, z)
  | isNaN x || isNaN y || isNaN z = (0, 0, 0)
  | mag == 0 = (0, 0, 0)
  | otherwise = (x / mag, y / mag, z / mag)
 where
  mag :: Double
  mag = sqrt (x ^ 2 + y ^ 2 + z ^ 2)

dCost ::
  MapMetric ->
  Metric ->
  MetricDerivative ->
  SphereJacobian ->
  [IO SolidAngle] ->
  [(Coordinate, IO Sphere)] ->
  Int ->
  IO Double
dCost dt ds dds sphereJacobian config constraints n = case (point n, coord n, radius n, angle) of
  (Just q, Just qc, Just r, Just ang) ->
    sum
      <$> mapM
        ( \i ->
            let
              coordDAngle :: IO Vector3
              coordDAngle = do
                radius <- r
                sphereJacobian radius ang
             in
              case (point i, coord i) of
                (Just p, Just pc) -> do
                  p1 <- p
                  q1 <- q
                  time <- dt pc qc
                  jacobian <- coordDAngle <&> dot3 (dds p1 q1)
                  return (2 * (time - ds p1 q1) * jacobian)
                _ -> return 0
        )
        [1 .. length constraints]
  _ -> return 0
 where
  angle :: Maybe (IO SolidAngle)
  angle = case config !!? n of
    Just solidAngle -> Just solidAngle
    _ -> Nothing

  point :: Int -> Maybe (IO Point)
  point i = case constraints !!? i of
    Just (_, surface) -> case config !!? i of
      Just solidAngle -> Just (surface <*> solidAngle)
      _ -> Nothing
    _ -> Nothing

  coord :: Int -> Maybe Coordinate
  coord i = case constraints !!? i of
    Just (coords, _) -> Just coords
    _ -> Nothing

  radius :: Int -> Maybe (IO Double)
  radius i = case constraints !!? i of
    Just (_, surface) ->
      Just
        ( do
            r <- surface <*> return (0, 0)
            return (mag r)
        )
    _ -> Nothing

dCostdTheta ::
  MapMetric ->
  Metric ->
  MetricDerivative ->
  [IO SolidAngle] ->
  [(Coordinate, IO Sphere)] ->
  Int ->
  IO Double
dCostdTheta dt ds dds = dCost dt ds dds jacobianTheta
 where
  jacobianTheta :: SphereJacobian
  jacobianTheta r ang = do
    (theta, phi) <- ang
    return (-(r * sin phi * sin theta), r * sin phi * cos theta, 0)

dCostdPhi ::
  MapMetric ->
  Metric ->
  MetricDerivative ->
  [IO SolidAngle] ->
  [(Coordinate, IO Sphere)] ->
  Int ->
  IO Double
dCostdPhi dt ds ddt = dCost dt ds ddt jacobianPhi
 where
  jacobianPhi :: SphereJacobian
  jacobianPhi r ang = do
    (theta, phi) <- ang
    return (r * cos phi * cos theta, r * cos phi * sin theta, -(r * sin phi))

centerCost ::
  GridSchema -> MapMetric -> Metric -> [SolidAngle] -> GridEntry (IO Point) -> IO Double
centerCost schema dt ds config center = cost dt ds config constraints
 where
  constraints :: [(Coordinate, IO Sphere)]
  constraints = corners schema dt center

start :: [IO SolidAngle]
start =
  map return [(tau / 8, 0), (tau / 4 + tau / 8, 0), (tau / 2 + tau / 8, 0), (-(tau / 8), 0)]

descend ::
  Int ->
  Int ->
  Double ->
  MapMetric ->
  Metric ->
  MetricDerivative ->
  [(Coordinate, IO Sphere)] ->
  [IO SolidAngle] ->
  [IO SolidAngle]
descend i n rate dt ds ddt constraints params = if i < n then descend (i + 1) n rate dt ds ddt constraints params' else params
 where
  params' :: [IO SolidAngle]
  params' =
    map
      ( \i -> do
          dTheta <- dTheta i
          dPhi <- dPhi i
          theta <- theta i
          phi <- phi i
          return (theta - rate * dTheta, phi - rate * dPhi)
      )
      [1 .. length params]

  theta :: Int -> IO Double
  theta i = case params !!? i of
    Just ang -> fst <$> ang
    Nothing -> return 0

  phi :: Int -> IO Double
  phi i = case params !!? i of
    Just ang -> snd <$> ang
    Nothing -> return 0

  dTheta :: Int -> IO Double
  dTheta = dCostdTheta dt ds ddt params constraints

  dPhi :: Int -> IO Double
  dPhi = dCostdPhi dt ds ddt params constraints

descent ::
  GridSchema ->
  MapMetric ->
  Metric ->
  MetricDerivative ->
  GridEntry (IO Point) ->
  [IO SolidAngle]
descent schema dt ds dds center = descend 0 iterations eta dt ds dds constraints start
 where
  constraints :: [(Coordinate, IO Sphere)]
  constraints = corners schema dt center

project :: [(Coordinate, IO Sphere)] -> [IO SolidAngle] -> [(Coordinate, IO Point)]
project constraints config = map (\i -> (coord i, constraint i <*> angle i)) [1 .. length constraints]
 where
  angle :: Int -> IO SolidAngle
  angle i = fromMaybe (return (0, 0)) (config !!? i)

  constraint :: Int -> IO Sphere
  constraint i = case constraints !!? i of
    Just (_, surface) -> surface
    Nothing -> return (sphere 0)

  coord :: Int -> Coordinate
  coord i = case constraints !!? i of
    Just (coord, _) -> coord
    Nothing -> (0, 0)

embedSurrounding :: GridSchema -> GridEntry (IO Point) -> [(Coordinate, IO Point)]
embedSurrounding schema center = project constraints (descent schema distance ds dds center)
 where
  ds :: Metric
  ds (px, py, pz) (qx, qy, qz) =
    let result = mag (qx - px, qy - py, qz - pz)
     in if isNaN result then 0 else result

  dds :: MetricDerivative
  dds (px, py, pz) (qx, qy, qz) =
    let result = magDeriv (qx - px, qy - py, qz - pz)
     in if any isNaN [(\(x, y, z) -> x) result, (\(x, y, z) -> y) result, (\(x, y, z) -> z) result]
          then (0, 0, 0)
          else result

  constraints :: [(Coordinate, IO Sphere)]
  constraints = corners schema distance center

divide ::
  IO (Grid (IO Point)) ->
  GridSchema ->
  GridEntry (IO Point) ->
  IO (Grid (IO Point), [(GridSchema, GridEntry (IO Point))])
divide grid schema@((cx, cy), w, h, nw, nh) center = do
  newGrid <- grid'
  let newGrids = grids
  return (newGrid, newGrids)
 where
  surroundings :: [(Coordinate, IO Point)]
  surroundings = embedSurrounding schema center

  grids :: [(GridSchema, GridEntry (IO Point))]
  grids =
    map
      ( \i ->
          case surroundings !!? i of
            Just (coord, point) -> (schema' coord i, (plot schema coord, [point]))
            _ -> (schema, (plot schema (0, 0), []))
      )
      [0 .. length surroundings - 1]

  schema' :: Coordinate -> Int -> GridSchema
  schema' (x, y) i = case i of
    0 -> ((x + w / 4, y - w / 4), w / 2, h / 2, nw `div` 2, nh `div` 2)
    1 -> ((x - w / 4, y - w / 4), w / 2, h / 2, nw `div` 2, nh `div` 2)
    2 -> ((x + w / 4, y + w / 4), w / 2, h / 2, nw `div` 2, nh `div` 2)
    3 -> ((x - w / 4, y - w / 4), w / 2, h / 2, nw `div` 2, nh `div` 2)

  grid' :: IO (Grid (IO Point))
  grid' = foldr update grid surroundings

  update :: (Coordinate, IO Point) -> IO (Grid (IO Point)) -> IO (Grid (IO Point))
  update (coord, point) gridM = do
    grid <- gridM
    return (splice grid (plot schema coord) point)

embedCenter ::
  GridSchema -> Grid (IO Point) -> GridEntry (IO Point) -> (Coordinate, IO Point)
embedCenter schema@((cx, cy), w, h, nw, nh) grid center = ((cx, cy), vectorAvg)
 where
  -- Custom adjacent function that doesn't require Eq constraint
  adjacentNoEq ::
    Grid a -> GridSchema -> Double -> Double -> Coordinate -> [(Coordinate, [a])]
  adjacentNoEq grid schema@((cx, cy), w, h, nw, nh) boxw boxh (x, y) =
    let
      neighbors = [(x - boxw / 2, y), (x + boxw / 2, y), (x, y - boxh / 2), (x, y + boxh / 2)]
      visitedNoEq coord = (not . null) (fetch grid (plot schema coord))
     in
      map (\(x, y) -> ((x, y), fetch grid (plot schema (x, y)))) (filter visitedNoEq neighbors)

  neighbors :: IO [(Coordinate, [IO Point])]
  neighbors = do
    let int = fst center
        centerM = sequence (snd center)
    center <- centerM
    return (adjacentNoEq grid schema w h (cx, cy))

  allPoints :: IO [IO Point]
  allPoints = do
    points <- neighbors
    let discretePoints = map snd points
        combinedPoints = concat discretePoints
    return combinedPoints

  vecAdd :: IO Point -> IO Point -> IO Point
  vecAdd p q = do
    (a1, b1, c1) <- p
    (a2, b2, c2) <- q
    return (a1 + a2, b1 + b2, c1 + c2)

  vecDiv :: Point -> Double -> Point
  vecDiv (a, b, c) d = (a / d, b / d, c / d)

  vectorAvg :: IO Point
  vectorAvg = do
    points <- allPoints
    vecSum <- foldr vecAdd (return (0, 0, 0)) points
    return (vecSum `vecDiv` fromIntegral (length points))

step ::
  GridSchema ->
  Grid (IO Point) ->
  GridEntry (IO Point) ->
  IO [(GridSchema, Grid (IO Point), GridEntry (IO Point))]
step schema grid entry = do
  let embeddings = embedSurrounding schema entry
  (newGrid, newGrids) <- divide (return grid) schema entry
  let centers =
        map
          (\(nscheme, nentry) -> (nscheme, newGrid, toGridEntry (embedCenter nscheme grid nentry)))
          newGrids
  return centers
 where
  toGridEntry :: (Coordinate, IO Point) -> GridEntry (IO Point)
  toGridEntry (coord, point) = (plot schema coord, [point])

tile ::
  GridSchema ->
  Grid (IO Point) ->
  GridEntry (IO Point) ->
  Int ->
  Int ->
  IO [(GridSchema, Grid (IO Point), GridEntry (IO Point))]
tile schema grid entry i n =
  if i >= n
    then return [(schema, grid, entry)]
    else do
      new <- step schema grid entry
      results <- mapM (\(nschema, ngrid, nentry) -> tile nschema ngrid nentry (i + 1) n) new
      return (concat results)

uv :: GridSchema -> Coordinate -> IO Point
uv schema@((cx, cy), w, h, nw, nh) (x, y) = do
  -- Calculate time travel distance from point to center
  timeDist <- distance (x, y) (cx, cy)

  -- Calculate vector from center to point
  let dx = x - cx
  let dy = y - cy

  -- Scale factor based on time travel distance (normalize to reasonable range)
  let scaleFactor = if timeDist > 0 then timeDist / 3600.0 else 0 -- Convert seconds to hours for scaling

  -- Keep point on line from center, but scale based on time travel distance
  let scaledX = cx + dx * (1.0 + scaleFactor)
  let scaledY = cy + dy * (1.0 + scaleFactor)
  let scaledZ = scaleFactor * 1000.0 -- Z represents time travel effect in meters
  return (scaledX, scaledY, scaledZ)

getUV :: GridSchema -> Coordinate -> IO Point
getUV = uv
