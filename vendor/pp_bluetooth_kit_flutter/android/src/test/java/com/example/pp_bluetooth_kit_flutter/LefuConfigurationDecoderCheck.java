package com.example.pp_bluetooth_kit_flutter;
import java.util.Base64;
import javax.crypto.BadPaddingException;
public class LefuConfigurationDecoderCheck {
 public static void main(String[] args) throws Exception {
  String encrypted = "Rmw4L05FS2FSQi9mQ3VReXJqWG1kMzZDRHVjWENiL2NkQTQ3MHdBNnpLZmVzc0JPY3VsdkE1c2lxRlJyUDFPdHUrT0JhV3J2UGlvWitUaXBMdUh4Vnc9PQ==";
  String expected = "[{\"deviceName\":\"LFSc\",\"sign\":\"CA0207\",\"peripheralType\":7}]";
  String actual = LefuConfigurationDecoder.decode("test-app-key", "test-app-secret", encrypted, Base64.getMimeDecoder()::decode);
  if (!actual.equals(expected)) throw new AssertionError("Vendor-format fixture did not decode");
  try {LefuConfigurationDecoder.decode("test-app-key", "wrong-secret", encrypted, Base64.getMimeDecoder()::decode); throw new AssertionError("Wrong key accepted");}
  catch (BadPaddingException expectedFailure) {}
  try {LefuConfigurationDecoder.decode("test-app-key", "test-app-secret", "!invalid!", Base64.getDecoder()::decode); throw new AssertionError("Malformed configuration accepted");}
  catch (IllegalArgumentException expectedFailure) {}
  System.out.println("Configuration decoder checks passed: valid fixture, wrong key, malformed input.");
 }
}
