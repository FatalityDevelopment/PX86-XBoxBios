/*******************************************************************************
 Animation - its memory

 One block at a fixed place, allocated when the animation starts:

 $83000000  two pictures of 640 x 480 that take turns on the screen
 $83258000  commands for the GPU, 512 KB for each picture
 $83358000  textures: logo, lights, liquid
 $833b4000  sound, 48000 pairs of samples a second
 $834e4000  variables
 $834f4000  sound of a later strike
 $83514000  sound of the vacuum
 $8354e000  picture of the message
 $83558000  sound of the power that fails
 $835c4000  end

 Places in the pictures are pairs of floats, x and y, from the middle of the orb.
 Floats are in xmm registers: a function's description names those that it takes.
 All of them may change in any function. While a picture is drawn, edi is where
 its next command goes.
 ******************************************************************************/

processor x86

define Show.Memory          $83000000
define Show.MemorySize      $005c4000
define Show.First           $03000000       // the same as physical addresses, first and last
define Show.Last            $035c3fff
define Show.Pictures        $03000000       // as the GPU sees them
define Show.PictureSize     $0012c000
define Show.Commands        $83258000
define Show.CommandsSize    $00080000
define Show.Logo            $83358000
define Show.Glow            $833a0000
define Show.Liquid          $833a4000
define Show.Halo            $833ac000
define Show.Sound           $833b4000
define Show.SoundSize       $00130000
define Show.Zap             $834f4000
define Show.Vacuum          $83514000
define Show.VacuumSize      $0003a000
define Show.Message         $8354e000
define Show.MessageSize     $0000a000       // 320 x 32
define Show.Failure         $83558000
define Show.Variables       $834e4000
define Show.VariablesSize   $00010000


//------------------------------------------------------------------------------
// Variables
//------------------------------------------------------------------------------
define Show.Frame           $834e4000       // frames since the start
define Show.Light           $834e4004       // how bright the orb is, 0 to 1
define Show.Magnet          $834e4008       // frames since the orb pulls at the rings
define Show.Random          $834e400c
define Show.Blanks          $834e4010       // K.Frames at the last picture
define Show.Number          $834e4014       // of the picture that is drawn
define Show.Turn            $834e4018       // 0 or 1: which of the two it is

define Show.Leaving         $834e401c       // frames since it began to go dark
define Orb.Half             $834e4020       // of the liquid that was made last
define Orb.Fade             $834e4024       // how visible the orb is, 0 to 1
define Rings.Least          $834e402c       // the rings are at least so visible
define Rings.Front          $834e4030       // for each ring: which half is in front
define Rings.Drop           $834e4038       // for each ring: how far below its place it is
define Rings.Below          $834e4040       // the same as a place, for the ring that is made
define Strike.Seen          $834e4050       // strikes in this picture
define Strike.Light         $834e4054
define Path.First           $834e4058
define Path.Last            $834e405c

define Pen.Fade             $834e4060       // how visible, 0 to $10000
define Pen.Blend            $834e4064
define Pen.Image            $834e4068       // image of the shape, or 0
define Pen.Shape            $834e406c       // where the count of its words belongs, or 0
define Pen.Color            $834e4074       // of an image
define Rings.Shine          $834e4078       // light in the metal of the row that is made
define Pen.Taper            $834e407c       // 1: bands end in a point
define Pen.Scale            $834e4080       // place * scale + shift = pixel
define Pen.Shift            $834e4090

define Place.From           $834e40a0       // of DrawImage, DrawStrike and others
define Place.To             $834e40b0
define Place.Way            $834e40c0

define Orb.Phases           $834e4100       // where each of the 16 swings is, in turns
define Rings.Axes           $834e4140       // x, y and z of a ring's own axes
define Show.Fence           $834e4180       // the GPU writes the number of a finished picture here
define Orb.Weights          $834e4200
define Orb.Outline          $834e4300
define Orb.OutlineEnd       $834e4710
define Orb.Columns          $834e4720
define Orb.RowIn            $834e4800
define Orb.RowWave          $834e4900
define Orb.RowBefore        $834e4a20
define Orb.Path             $834e4b20       // 17 points
define Orb.ForkPath         $834e4bb0       // 9 points
define Orb.Power            $834e4c00       // 33 points
define Sound.List           $834e4d80       // pieces of the sound
define Sound.Old            $834e4e80       // the last two samples
define Sound.Phase          $834e4e88
define Sound.Step           $834e4e8c
define Sound.Shift          $834e4e90
define Sound.End            $834e4e94
define Sound.ZapList        $834e4ea0
define Sound.VacuumList     $834e4eb0
define Sound.FailureList    $834e4ec0
define Orb.Lamps            $834e5000       // 4 tables of 256 words
define Node.Phases          $834e6000       // points of all grids: where each is in its swing,
define Node.Speeds          $834e6a40       // turns a frame,
define Node.Values          $834e7480       // sine
define Orb.Bolts            $834e8000
define Strike.Jags          $834e8e00       // $100 bytes for each strike
define Rings.Edges          $834e9400
define Rings.Corners        $834ea800
define Orb.Across           $834f0800       // Orb.Weights in columns, for 16, 8 and 4 texels
define Logo.Dark            $834f0a40       // how bright the logo is without power
define Goo.Place            $834f1000       // of DrawGoo: the middle of its root,
define Goo.Root             $834f1010       // half the width of the root, the neck and the end,
define Goo.Neck             $834f1014
define Goo.End              $834f1018
define Goo.Length           $834f101c       // and how far down the end is
define Goo.High             $834f1020
define Goo.Wide             $834f1030
define Goo.Rows             $834f1040       // half its width and the height, 20 rows
define Goo.RowsEnd          $834f10e0
define Strike.Number        $834f10e8       // of the one that is drawn
define Drips.Heat           $834f1300       // of the 14 places on the logo, 0 to 1
define Drips.Age            $834f1340       // frames since each is hot
define Drips.Size           56
define Drops.Count          $834f10e4       // number of the newest one
define Drop.New             $834f1380       // the one to add
define Drops.List           $834f1400       // 48 of them
define Drops.End            $834f1a00
define Puddles.List         $834f1a00       // 24 of them
define Puddles.End          $834f1d00
define Collapse.Fallen      $834f1d00       // how far the orb has fallen into itself, 0 to 1
define Pen.Vacuum           $834f1d04       // float: frames since the orb pulls at all places, or 0
define Pen.Keep             $834f1d10
define Show.Failing         $834f1d40       // frames since the power fails, or 0
define Show.Closing         $834f1d44       // after that: frames since a program can start, or 0
define Show.Rest            $834f1d48       // what is still seen then, 1 to 0
define Rings.Lit            $834f1d4c       // how bright the light of the orb is on the metal
define Rings.Speed          $834f1d50       // for each ring: how far it falls in a frame
define Orb.Colors           $834f0a00       // colors of 4 texels or of a corner, as floats
