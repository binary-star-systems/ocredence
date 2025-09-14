{-# LANGUAGE OverloadedStrings #-}

module Requests where

import Constants
import Grid

import Data.Aeson
import Data.Aeson.Types (Parser, parseMaybe)
import Data.ByteString.Lazy.Char8 qualified as BL
import Data.Vector (toList)
import Network.HTTP.Simple

tileRequest :: Int -> Int -> Int -> String
tileRequest x y z = tileServer ++ show z ++ "/" ++ show x ++ "/" ++ show y ++ ".png"

routeRequest :: String -> String -> String
routeRequest start end =
  routeServer
    ++ "/route/v1/car/"
    ++ start
    ++ ";"
    ++ end
    ++ "?overview=false&continue_straight=false"

fetchUrl :: String -> IO String
fetchUrl url = do
  response <- httpLBS (parseRequest_ url)
  return (BL.unpack (getResponseBody response))

stringify :: [String] -> String
stringify = intercalate ";"

distanceRequest :: [String] -> [String] -> String
distanceRequest start end =
  routeServer
    ++ "/table/v1/car/"
    ++ stringify start
    ++ ";"
    ++ stringify end
    ++ "?sources="
    ++ stringify startIndices
    ++ "&destinations="
    ++ stringify endIndices
 where
  startIndices :: [String]
  startIndices = map show [0 .. length start - 1]

  endIndices :: [String]
  endIndices = map show [length start .. length start + length end - 1]

routeTime :: String -> Double
routeTime jsonStr =
  fromMaybe 0.0 $ do
    value <- decode (BL.pack jsonStr) :: Maybe Value
    parseMaybe parser value
 where
  parser :: Value -> Parser Double
  parser = withObject "Root" $ \o -> do
    routes <- o .: "routes"
    case Data.Vector.toList routes of
      (firstRoute : _) -> withObject "Route" (.: "duration") firstRoute
      _ -> fail "routes array is empty"

-- TODO: parallelize distance evaluation with `distanceRequest`
distance :: Coordinate -> Coordinate -> IO Double
distance (x1, y1) (x2, y2)
  | isNaN x1 || isNaN y1 || isNaN x2 || isNaN y2 = return 0.0
  | otherwise = fetchUrl (routeRequest c1 c2) <&> routeTime
 where
  c1 :: String
  c1 = show x1 ++ "," ++ show y1

  c2 :: String
  c2 = show x2 ++ "," ++ show y2
