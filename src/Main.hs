module Main where

data Example = Example
  { name :: Text
  , age :: Int
  }
  deriving stock (Show, Eq)

{- |
 Main entry point.
-}
main :: IO ()
main = do
  putStrLn "Hello 🌎 (from hask)"
